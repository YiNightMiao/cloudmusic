package com.miao.cloudmusic.data

import android.content.Context
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue

/** The signed-in account and its playlists. One instance lives for the whole process. */
object Library {
    private const val STORE = "session"
    private const val KEY = "netease"
    private lateinit var context: Context

    var api by mutableStateOf(NetEase())
        private set
    var profile by mutableStateOf<UserProfile?>(null)
        private set
    var playlists by mutableStateOf<List<Playlist>>(emptyList())
        private set
    var loading by mutableStateOf(false)
        private set
    var error by mutableStateOf<String?>(null)
        private set

    val created get() = playlists.filter { it.ownerId == profile?.id }
    val collected get() = playlists.filter { it.ownerId != profile?.id }

    fun attach(context: Context) {
        if (::context.isInitialized) return
        this.context = context.applicationContext
        val saved = this.context.getSharedPreferences(STORE, Context.MODE_PRIVATE).getString(KEY, null)
        if (saved != null) api = NetEase(saved)
    }

    val hasSession get() = api.session != null

    /** Keeps the session of a client that just finished signing in. */
    fun adopt(client: NetEase) {
        val session = client.session ?: return
        context.getSharedPreferences(STORE, Context.MODE_PRIVATE).edit().putString(KEY, session).apply()
        api = client
    }

    fun signOut() {
        context.getSharedPreferences(STORE, Context.MODE_PRIVATE).edit().remove(KEY).apply()
        api = NetEase()
        profile = null
        playlists = emptyList()
        error = null
    }

    suspend fun refresh() {
        if (!hasSession || loading) return
        loading = true
        error = null
        try {
            val client = api
            val account = client.account()
            if (account == null) {
                error = "登录已失效，请重新登录。"
            } else {
                val lists = client.playlists(account.id)
                if (client === api) {
                    profile = account
                    playlists = lists
                }
            }
        } catch (failure: MusicException) {
            error = failure.message
        } finally {
            loading = false
        }
    }
}
