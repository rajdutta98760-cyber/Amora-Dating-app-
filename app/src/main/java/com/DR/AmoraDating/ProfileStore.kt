package Com.DR.AmoraDating

import android.content.Context

// User id used when the app runs without any Firebase account (offline mode)
const val OFFLINE_USER_ID = "local"

// Saves the profile on the device so the onboarding form is only filled once.
// Every value is stored per user id, so several accounts can share one phone.
class ProfileStore(context: Context) {
    private val prefs = context.applicationContext
        .getSharedPreferences("amora_store", Context.MODE_PRIVATE)

    private fun key(uid: String, field: String): String {
        return "u." + uid + "." + field
    }

    fun isOfflineMode(): Boolean {
        return prefs.getBoolean("offline_mode", false)
    }

    fun setOfflineMode(enabled: Boolean) {
        prefs.edit().putBoolean("offline_mode", enabled).apply()
    }

    fun save(uid: String, p: UserProfile) {
        prefs.edit()
            .putBoolean(key(uid, "saved"), true)
            .putString(key(uid, "name"), p.name)
            .putInt(key(uid, "age"), p.age)
            .putString(key(uid, "gender"), p.gender)
            .putString(key(uid, "city"), p.city)
            .putString(key(uid, "profession"), p.profession)
            .putString(key(uid, "statusTag"), p.statusTag)
            .putString(key(uid, "bio"), p.bio)
            .putString(key(uid, "interests"), p.interests.joinToString("|"))
            .apply()
    }

    fun load(uid: String): UserProfile? {
        if (!prefs.getBoolean(key(uid, "saved"), false)) return null
        val name = prefs.getString(key(uid, "name"), "") ?: ""
        if (name.isBlank()) return null
        val interests = (prefs.getString(key(uid, "interests"), "") ?: "")
            .split("|")
            .filter { it.isNotBlank() }
        return UserProfile(
            id = uid,
            name = name,
            age = prefs.getInt(key(uid, "age"), 24),
            gender = prefs.getString(key(uid, "gender"), "male") ?: "male",
            city = prefs.getString(key(uid, "city"), "") ?: "",
            profession = prefs.getString(key(uid, "profession"), "") ?: "",
            statusTag = prefs.getString(key(uid, "statusTag"), "")
                ?: AmoraData.STATUS_TAGS.first(),
            bio = prefs.getString(key(uid, "bio"), "") ?: "",
            interests = interests
        )
    }

    fun saveBlocked(uid: String, ids: List<String>) {
        prefs.edit()
            .putString(key(uid, "blocked"), ids.joinToString("|"))
            .apply()
    }

    fun loadBlocked(uid: String): List<String> {
        return (prefs.getString(key(uid, "blocked"), "") ?: "")
            .split("|")
            .filter { it.isNotBlank() }
    }
}
