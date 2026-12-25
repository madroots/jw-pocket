package app.jwpocket.tv

import android.app.Application
import app.jwpocket.core.CoreGraph
import app.jwpocket.media.MediaGraph
import app.jwpocket.media.PocketGraphOwner
import coil.ImageLoader
import coil.ImageLoaderFactory

class PocketTvApp : Application(), PocketGraphOwner, ImageLoaderFactory {

    override val core: CoreGraph by lazy {
        CoreGraph(this, BuildConfig.UPDATE_REPO, BuildConfig.UPDATE_APK, BuildConfig.VERSION_NAME, keepsHistory = false)
    }
    override val media: MediaGraph by lazy { MediaGraph(this, core) }

    override fun onCreate() {
        super.onCreate()
        core.languages.load(core.settings.current.languageCode)
        media.downloads
    }

    override fun newImageLoader(): ImageLoader = core.imageLoader()
}
