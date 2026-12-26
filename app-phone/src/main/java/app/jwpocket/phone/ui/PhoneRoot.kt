package app.jwpocket.phone.ui

import android.Manifest
import android.app.Activity
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.os.Build
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.annotation.StringRes
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.automirrored.rounded.MenuBook
import androidx.compose.material.icons.rounded.GridView
import androidx.compose.material.icons.rounded.Home
import androidx.compose.material.icons.rounded.Search
import androidx.compose.material.icons.rounded.VideoLibrary
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.MaterialTheme
import androidx.compose.material.icons.automirrored.outlined.MenuBook
import androidx.compose.material.icons.outlined.GridView
import androidx.compose.material.icons.outlined.Home
import androidx.compose.material.icons.outlined.Search
import androidx.compose.material.icons.outlined.VideoLibrary
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Snackbar
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.withFrameNanos
import kotlinx.coroutines.launch
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.core.content.ContextCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import androidx.navigation.NavHostController
import androidx.navigation.NavType
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.currentBackStackEntryAsState
import androidx.navigation.compose.rememberNavController
import androidx.navigation.navArgument
import app.jwpocket.core.data.LibraryRepository
import app.jwpocket.core.model.Video
import app.jwpocket.core.util.formatBytes
import app.jwpocket.phone.R
import app.jwpocket.phone.ui.details.DetailsSheet
import app.jwpocket.phone.ui.player.FullPlayer
import app.jwpocket.phone.ui.player.MiniPlayer
import app.jwpocket.phone.ui.screens.AlbumScreen
import app.jwpocket.phone.ui.screens.BibleBookScreen
import app.jwpocket.phone.ui.screens.BibleScreen
import app.jwpocket.phone.ui.screens.BrowseScreen
import app.jwpocket.phone.ui.screens.CategoryScreen
import app.jwpocket.phone.ui.screens.HistoryScreen
import app.jwpocket.phone.ui.screens.HomeScreen
import app.jwpocket.phone.ui.screens.LanguageScreen
import app.jwpocket.phone.ui.screens.DownloadKind
import app.jwpocket.phone.ui.screens.LibraryDownloadsScreen
import app.jwpocket.phone.ui.screens.LibraryFavoritesScreen
import app.jwpocket.phone.ui.screens.LibraryScreen
import app.jwpocket.phone.ui.screens.PastFrame
import app.jwpocket.phone.ui.screens.SearchScreen
import app.jwpocket.phone.ui.screens.SectionScreen
import app.jwpocket.phone.ui.screens.SettingsScreen
import app.jwpocket.phone.ui.screens.SubtitleLanguageScreen
import app.jwpocket.phone.ui.screens.categoryTitle
import app.jwpocket.phone.ui.theme.Pocket

/** Window-level state shared with the activity (picture-in-picture, rotation, notification taps). */
class PhoneUiState {
    var expanded by mutableStateOf(false)
    var inPictureInPicture by mutableStateOf(false)
    /** The video fills the screen (the full-screen button). On phones this goes with turning the phone sideways. */
    var fullscreen by mutableStateOf(false)
    /** A video whose details a tapped notification asked for; cleared once shown. */
    var openDetails by mutableStateOf<Video?>(null)
    /** The launch animation is over (or didn't play): cards may show now, never over it. */
    var launched by mutableStateOf(false)
}

/** [icon] for the tab you're on, [outlined] for the others. */
private enum class Tab(val route: String, @StringRes val label: Int, val icon: ImageVector, val outlined: ImageVector) {
    Home("home", R.string.nav_home, Icons.Rounded.Home, Icons.Outlined.Home),
    Browse("browse", R.string.nav_browse, Icons.Rounded.GridView, Icons.Outlined.GridView),
    Bible("bible", R.string.nav_bible, Icons.AutoMirrored.Rounded.MenuBook, Icons.AutoMirrored.Outlined.MenuBook),
    Search("search", R.string.nav_search, Icons.Rounded.Search, Icons.Outlined.Search),
    Library("library", R.string.nav_library, Icons.Rounded.VideoLibrary, Icons.Outlined.VideoLibrary),
}

/** Routes that draw their own header instead of the top bar. */
private val OWN_HEADER = setOf("home", "search", "library", "bible", "bible/{book}", "history", "history/bible")

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun PhoneRoot(ui: PhoneUiState, onPictureInPicture: () -> Unit, onToggleFullscreen: (Boolean) -> Unit) {
    val pocket = LocalPocket.current
    val connection = pocket.media.player
    // Not the full state: it changes twice a second with the position, which would rebuild this whole screen.
    val playback by connection.nowPlaying.collectAsState()
    val scope = rememberCoroutineScope()
    val nav = rememberNavController()
    val entry by nav.currentBackStackEntryAsState()
    val route = entry?.destination?.route
    var tab by rememberSaveable { mutableStateOf(Tab.Home) }
    var details by remember { mutableStateOf<Pair<Video, List<Video>>?>(null) }
    val snackbar = remember { SnackbarHostState() }
    val landscape = LocalConfiguration.current.orientation == Configuration.ORIENTATION_LANDSCAPE
    // Phones stay upright and turn sideways only for full screen, so there landscape *is* full screen.
    // A tablet turns freely: full screen is the button's choice, in either orientation.
    val fullscreen = if (isLargeScreen()) ui.fullscreen else landscape
    val setFullscreen = { on: Boolean -> ui.fullscreen = on; onToggleFullscreen(on) }
    val context = LocalContext.current

    val progressState = pocket.core.progress.states.collectAsState()
    val downloadsState = pocket.media.downloads.items.collectAsState()
    val favoritesState = pocket.core.favorites.ids.collectAsState()
    val marks = remember(progressState, downloadsState, favoritesState) { VideoMarks(progressState, downloadsState, favoritesState) }
    val actions = remember(connection) {
        VideoActions(
            open = { video, row -> details = video to row },
            play = { video, row, fromStart ->
                connection.play(video, row, fromStart)
                details = null
                ui.expanded = true
            },
            playFrom = { video, startAtMs ->
                connection.play(video, listOf(video), startAtMs = startAtMs)
                details = null
                ui.expanded = true
            },
        )
    }

    // A tapped new-video notification: show that video's details (its row is just the video).
    LaunchedEffect(ui.openDetails) {
        ui.openDetails?.let { video ->
            details = video to listOf(video)
            ui.openDetails = null
        }
    }

    // Download notifications need permission on Android 13+: ask at the first download.
    val notificationPermission = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) {}
    val downloadCount = marks.downloads.value.size
    LaunchedEffect(downloadCount > 0) {
        if (downloadCount > 0 && Build.VERSION.SDK_INT >= 33 &&
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) notificationPermission.launch(Manifest.permission.POST_NOTIFICATIONS)
    }

    // Full-screen video: hide the system bars.
    val view = LocalView.current
    val immersive = ui.expanded && fullscreen && playback.active
    DisposableEffect(immersive) {
        val window = (view.context as? Activity)?.window
        if (window != null) {
            val controller = WindowCompat.getInsetsController(window, view)
            controller.systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            if (immersive) controller.hide(WindowInsetsCompat.Type.systemBars()) else controller.show(WindowInsetsCompat.Type.systemBars())
        }
        onDispose { }
    }
    LaunchedEffect(playback.active) { if (!playback.active) ui.expanded = false }

    val updates by pocket.core.updates.state.collectAsState()
    // No theme picked yet (new install, or the first start of the version that brought themes): ask once.
    val themePicked = pocket.core.settings.settings.collectAsState().value.theme != null
    LaunchedEffect(updates.message) {
        updates.message?.let {
            snackbar.showSnackbar(it)
            pocket.core.updates.consumeMessage()
        }
    }

    // Text and icons default to light colours everywhere, also on the full player layer.
    val snack = remember(snackbar, scope) { PocketSnackbar(snackbar, scope) }
    CompositionLocalProvider(
        LocalMarks provides marks, LocalVideoActions provides actions, LocalSnackbar provides snack, LocalContentColor provides Pocket.TextPrimary,
    ) {
        Box(Modifier.fillMaxSize()) {
            // Phones: tabs along the bottom. Large screens: a rail down the left, so the content keeps its height.
            val large = isLargeScreen()
            val openTab = { t: Tab ->
                tab = t
                // The tab's spring gets its first frame before the new screen is built.
                scope.launch {
                    withFrameNanos { }
                    nav.navigate(t.route) {
                        popUpTo(nav.graph.startDestinationId) { saveState = true }
                        launchSingleTop = true
                        restoreState = true
                    }
                }
            }
            Row(Modifier.fillMaxSize()) {
                if (large) PocketTabRail {
                    val activeDownloads = marks.downloads.value.values.count { it.isActive }
                    Tab.entries.forEach { t ->
                        PocketRailTab(
                            selected = tab == t, icon = t.outlined, selectedIcon = t.icon, label = stringResource(t.label),
                            badge = if (t == Tab.Library) activeDownloads else 0, onClick = { openTab(t) },
                        )
                    }
                }
                Scaffold(
                    modifier = Modifier.weight(1f),
                    contentWindowInsets = WindowInsets(0),
                    containerColor = Pocket.Background,
                    topBar = {
                        if (route != null && route !in OWN_HEADER) {
                            TopAppBar(
                                title = { Text(titleFor(route, entry?.arguments), maxLines = 1) },
                                navigationIcon = {
                                    if (route != "browse") IconButton(onClick = { nav.popBackStack() }) { Icon(Icons.AutoMirrored.Rounded.ArrowBack, stringResource(R.string.nav_back)) }
                                },
                                colors = TopAppBarDefaults.topAppBarColors(containerColor = Pocket.Background),
                            )
                        }
                    },
                    bottomBar = {
                        Column(if (large) Modifier.navigationBarsPadding() else Modifier) {
                            // Only one picture can show the video: the mini player steps aside while the full one is open.
                            if (playback.active && !ui.expanded) MiniPlayerWithState(onExpand = { ui.expanded = true })
                            if (!large) PocketTabBar {
                                val activeDownloads = marks.downloads.value.values.count { it.isActive }
                                Tab.entries.forEach { t ->
                                    PocketTab(
                                        selected = tab == t,
                                        icon = t.outlined,
                                        selectedIcon = t.icon,
                                        label = stringResource(t.label),
                                        badge = if (t == Tab.Library) activeDownloads else 0,
                                        onClick = { openTab(t) },
                                    )
                                }
                            }
                        }
                    },
                    snackbarHost = {
                        SnackbarHost(snackbar) { data ->
                            // The action (Undo) in a colour that reads on the snackbar, light in dark themes and dark in light ones.
                            Snackbar(data, actionColor = if (Pocket.palette.light) Pocket.AccentOnImage else lerp(Pocket.Accent, Color.Black, 0.3f))
                        }
                    },
                ) { padding ->
                    PocketNavHost(nav, padding, onTab = { tab = it })
                }
            }
            // Looking back at a past run or a year: its colour round the whole screen, on the Bible screens.
            if (route == "bible" || route?.startsWith("bible/") == true) PastFrame()

            AnimatedVisibility(
                visible = ui.expanded && playback.active,
                enter = slideInVertically(tween(280)) { it } + fadeIn(tween(200)),
                exit = slideOutVertically(tween(240)) { it } + fadeOut(tween(200)),
            ) {
                // Read here, in the player's own scope: the position's updates redraw only the player.
                val state by connection.state.collectAsState()
                FullPlayer(
                    state = state,
                    fullscreen = fullscreen,
                    onCollapse = { ui.expanded = false; setFullscreen(false) },
                    onPictureInPicture = onPictureInPicture,
                    onToggleFullscreen = { setFullscreen(!fullscreen) },
                )
            }
        }

        details?.let { (video, row) ->
            DetailsSheet(video, onPlay = { fromStart -> actions.play(video, row, fromStart) }, onDismiss = { details = null })
        }

        if (!themePicked) ThemePickerDialog { palette -> pocket.core.settings.update { it.copy(theme = palette.key) } }

        // A feature new since the last version: one card, once (after the launch animation, the theme and any update question).
        WhatsNew(enabled = ui.launched && themePicked && !updates.showDialog && updates.downloadProgress == null) { action ->
            when (action) {
                FeatureAction.BibleRuns -> {
                    details = null
                    ui.expanded = false
                    setFullscreen(false)
                    tab = Tab.Bible
                    nav.navigate(Tab.Bible.route) {
                        popUpTo(nav.graph.startDestinationId) { saveState = true }
                        launchSingleTop = true
                        restoreState = true
                    }
                    // The Bible tab at its start (its saved stack may end in History), where the tour lights ⋮.
                    nav.popBackStack("bible", inclusive = false)
                    pocket.tour.step = TourStep.Menu
                }
            }
        }
        RunsTourOverlay()

        if (updates.showDialog && themePicked) {
            val update = updates.available!!
            AlertDialog(
                onDismissRequest = pocket.core.updates::dismiss,
                title = { Text(stringResource(R.string.update_available_title, update.versionName)) },
                text = { UpdateNotes(update) },
                confirmButton = { TextButton(onClick = pocket.core.updates::install) { Text(stringResource(R.string.update_install), color = Pocket.Accent) } },
                dismissButton = { TextButton(onClick = pocket.core.updates::dismiss) { Text(stringResource(R.string.update_later)) } },
                containerColor = Pocket.SurfaceHigh,
            )
        }
        updates.downloadProgress?.let { p ->
            AlertDialog(
                onDismissRequest = {},
                title = { Text(stringResource(R.string.update_downloading)) },
                text = {
                    Column {
                        LinearProgressIndicator(progress = { p }, color = Pocket.Accent, modifier = Modifier.fillMaxWidth())
                        Spacer(Modifier.height(8.dp))
                        Text(stringResource(R.string.common_percent, (p * 100).toInt()))
                    }
                },
                confirmButton = {},
                containerColor = Pocket.SurfaceHigh,
            )
        }
    }
}

/** The mini player and the full player state, in its own scope: position updates redraw only the mini player. */
@Composable
private fun MiniPlayerWithState(onExpand: () -> Unit) {
    val state by LocalPocket.current.media.player.state.collectAsState()
    MiniPlayer(state, onExpand = onExpand)
}

@Composable
private fun titleFor(route: String, args: android.os.Bundle?): String = when {
    route == "browse" -> stringResource(R.string.nav_browse)
    route == "settings" -> stringResource(R.string.nav_settings)
    route == "language" -> stringResource(R.string.nav_library_language)
    route == "subtitles" -> stringResource(R.string.nav_subtitle_language)
    route == "library/favorites" -> stringResource(R.string.library_favorites)
    route.startsWith("library/downloads/") -> DownloadKind.from(args?.getString("kind"))?.let { stringResource(it.label) }.orEmpty()
    route.startsWith("category/") -> categoryTitle(args?.getString("key").orEmpty())
    route.startsWith("section/") -> categoryTitle(args?.getString("cat").orEmpty(), args?.getString("sec"))
    route.startsWith("album/") -> categoryTitle(LibraryRepository.AUDIO, args?.getString("sec"))
    else -> ""
}

@Composable
private fun PocketNavHost(nav: NavHostController, padding: androidx.compose.foundation.layout.PaddingValues, onTab: (Tab) -> Unit) {
    val openCategory: (String) -> Unit = { key -> nav.navigate("category/$key") }
    val openLibrary: () -> Unit = { onTab(Tab.Library); nav.navigate("library") { launchSingleTop = true } }
    val openBrowse: () -> Unit = { onTab(Tab.Browse); nav.navigate("browse") { launchSingleTop = true } }
    val openBible: () -> Unit = {
        onTab(Tab.Bible)
        nav.navigate("bible") {
            popUpTo(nav.graph.startDestinationId) { saveState = true }
            launchSingleTop = true
            restoreState = true
        }
    }
    // Library › Recently played › History: everything played.
    val openHistory: () -> Unit = { nav.navigate("history") { launchSingleTop = true } }
    // The Bible tab's ⋮ › History, Bible chapters only. Once on the stack: from a book opened in it, ⋮ › History goes back to it.
    val openBibleHistory: () -> Unit = { nav.navigate("history/bible") { popUpTo("history/bible") { inclusive = true }; launchSingleTop = true } }
    NavHost(
        nav,
        startDestination = "home",
        enterTransition = { fadeIn(tween(180)) },
        exitTransition = { fadeOut(tween(120)) },
    ) {
        composable("home") {
            HomeScreen(
                contentPadding = padding,
                onOpenSettings = { nav.navigate("settings") },
                onOpenCategory = { openCategory(it.key) },
                onOpenDownloads = openLibrary,
                onOpenFavorites = { openLibrary(); nav.navigate("library/favorites") },
            )
        }
        composable("browse") { BrowseScreen(padding, onOpenCategory = { openCategory(it.key) }, onOpenAlbum = { nav.navigate("album/$it") }) }
        composable("album/{sec}") { e -> AlbumScreen(e.arguments?.getString("sec").orEmpty(), padding) }
        composable("bible") { BibleScreen(padding, onOpenBook = { book -> nav.navigate("bible/$book") }, onOpenHistory = openBibleHistory) }
        composable("bible/{book}", arguments = listOf(navArgument("book") { type = NavType.IntType })) { e ->
            BibleBookScreen(e.arguments?.getInt("book") ?: 1, padding, onBack = { nav.popBackStack() }, onOpenHistory = openBibleHistory)
        }
        for (bibleOnly in listOf(false, true)) composable(if (bibleOnly) "history/bible" else "history") {
            // A Bible entry plays on in its book, on the Bible tab.
            HistoryScreen(
                padding, bibleOnly, onBack = { nav.popBackStack() },
                // The Bible tab, at its start (its saved stack may hold History itself).
                onOpenBible = { openBible(); nav.popBackStack("bible", inclusive = false) },
                // From the Bible tab's own History, Back from the book returns to it; from Library's, to the Bible tab's start.
                onOpenBook = { book ->
                    openBible()
                    if (!bibleOnly) nav.popBackStack("bible", inclusive = false)
                    nav.navigate("bible/$book") { launchSingleTop = true }
                },
            )
        }
        composable("search") { SearchScreen(padding) { openCategory(it.key) } }
        composable("library") {
            LibraryScreen(
                padding,
                onBrowse = openBrowse,
                onOpenDownloads = { kind -> nav.navigate("library/downloads/${kind.name}") },
                onOpenFavorites = { nav.navigate("library/favorites") },
                onOpenHistory = openHistory,
            )
        }
        composable("library/downloads/{kind}") { e ->
            LibraryDownloadsScreen(
                DownloadKind.from(e.arguments?.getString("kind")) ?: DownloadKind.Videos, padding,
                onBrowse = openBrowse,
                onOpenBible = openBible,
            )
        }
        composable("library/favorites") { LibraryFavoritesScreen(padding, onBrowse = openBrowse) }
        composable("settings") {
            ReadableWidth {
                SettingsScreen(
                    padding,
                    onOpenLanguage = { nav.navigate("language") },
                    onOpenSubtitles = { nav.navigate("subtitles") },
                    onOpenDownloads = openLibrary,
                )
            }
        }
        composable("language") { ReadableWidth { LanguageScreen(padding) { nav.popBackStack() } } }
        composable("subtitles") { ReadableWidth { SubtitleLanguageScreen(padding) { nav.popBackStack() } } }
        composable("category/{key}") { e ->
            val key = e.arguments?.getString("key").orEmpty()
            CategoryScreen(key, padding) { section -> nav.navigate("section/$key/$section") }
        }
        composable("section/{cat}/{sec}") { e ->
            SectionScreen(e.arguments?.getString("cat").orEmpty(), e.arguments?.getString("sec").orEmpty(), padding)
        }
    }
}
