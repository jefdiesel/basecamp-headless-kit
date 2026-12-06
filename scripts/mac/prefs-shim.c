/*
 * prefs-shim.c — DYLD_INSERT_LIBRARIES shim isolating Logos QSettings on macOS.
 *
 * Qt's native macOS QSettings calls CFPreferences / cfprefsd, which ignores HOME
 * and CFFIXED_USER_HOME and writes straight to the real ~/Library/Preferences
 * (e.g. com.logos.LogosBasecamp, including LogosDesignSystem.theme).
 *
 * When BHK_PREFS_SUFFIX is set (bc-run-mac.sh sets it to RUN), any CFPreferences
 * application ID starting with "com.logos." or "co.logos." (case-insensitive) is
 * rewritten to "<id>.bhk-<BHK_PREFS_SUFFIX>". Every other ID (Apple domains,
 * NSGlobalDomain, kCFPreferencesAnyApplication, etc.) is passed through untouched.
 * If BHK_PREFS_SUFFIX is unset or empty, the shim changes nothing.
 * Set BHK_PREFS_DEBUG=1 to log each rewrite once per original ID to stderr.
 *
 * Build:
 *   clang -dynamiclib -arch arm64 -framework CoreFoundation -o prefs-shim.dylib prefs-shim.c
 */

#include <CoreFoundation/CoreFoundation.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define DYLD_INTERPOSE(_replacement, _replacee) \
    __attribute__((used)) static struct { \
        const void *replacement; \
        const void *replacee; \
    } _interpose_##_replacee \
    __attribute__((section("__DATA,__interpose"))) = { \
        (const void *)(unsigned long)&_replacement, \
        (const void *)(unsigned long)&_replacee \
    };

static pthread_once_t g_init_once = PTHREAD_ONCE_INIT;
static CFStringRef g_suffix_tag = NULL; /* ".bhk-<BHK_PREFS_SUFFIX>", or NULL when disabled */
static int g_debug = 0;

typedef struct LoggedId {
    char *id;
    struct LoggedId *next;
} LoggedId;

static pthread_mutex_t g_log_lock = PTHREAD_MUTEX_INITIALIZER;
static LoggedId *g_logged = NULL;

static void init_shim(void) {
    const char *suffix = getenv("BHK_PREFS_SUFFIX");
    if (suffix && suffix[0] != '\0') {
        CFStringRef suf = CFStringCreateWithCString(
            kCFAllocatorDefault, suffix, kCFStringEncodingUTF8);
        if (suf) {
            g_suffix_tag = CFStringCreateWithFormat(
                kCFAllocatorDefault, NULL, CFSTR(".bhk-%@"), suf);
            CFRelease(suf);
        }
    }
    const char *dbg = getenv("BHK_PREFS_DEBUG");
    if (dbg && strcmp(dbg, "1") == 0) {
        g_debug = 1;
    }
}

static void log_rewrite_once(CFStringRef orig, CFStringRef rewritten) {
    if (!g_debug) return;
    char orig_buf[512];
    char rew_buf[512];
    if (!CFStringGetCString(orig, orig_buf, sizeof(orig_buf), kCFStringEncodingUTF8)) return;
    if (!CFStringGetCString(rewritten, rew_buf, sizeof(rew_buf), kCFStringEncodingUTF8)) return;

    pthread_mutex_lock(&g_log_lock);
    for (LoggedId *n = g_logged; n != NULL; n = n->next) {
        if (strcmp(n->id, orig_buf) == 0) {
            pthread_mutex_unlock(&g_log_lock);
            return;
        }
    }
    size_t len = strlen(orig_buf) + 1;
    LoggedId *node = (LoggedId *)malloc(sizeof(LoggedId));
    char *copy = (char *)malloc(len);
    if (node && copy) {
        memcpy(copy, orig_buf, len);
        node->id = copy;
        node->next = g_logged;
        g_logged = node;
    } else {
        free(node);
        free(copy);
    }
    fprintf(stderr, "[prefs-shim] %s -> %s\n", orig_buf, rew_buf);
    pthread_mutex_unlock(&g_log_lock);
}

static int has_prefix_ci(CFStringRef str, CFStringRef prefix) {
    CFIndex plen = CFStringGetLength(prefix);
    if (CFStringGetLength(str) < plen) return 0;
    return CFStringCompareWithOptions(
        str, prefix, CFRangeMake(0, plen), kCFCompareCaseInsensitive) == kCFCompareEqualTo;
}

/* Returns a newly created CFStringRef (caller must CFRelease) if rewritten, else NULL. */
static CFStringRef rewrite_app_id(CFStringRef appID) {
    pthread_once(&g_init_once, init_shim);
    if (!g_suffix_tag || !appID) return NULL;
    if (!has_prefix_ci(appID, CFSTR("com.logos.")) &&
        !has_prefix_ci(appID, CFSTR("co.logos."))) {
        return NULL;
    }
    if (CFStringHasSuffix(appID, g_suffix_tag)) return NULL;

    CFStringRef rewritten = CFStringCreateWithFormat(
        kCFAllocatorDefault, NULL, CFSTR("%@%@"), appID, g_suffix_tag);
    if (rewritten) {
        log_rewrite_once(appID, rewritten);
    }
    return rewritten;
}

static CFPropertyListRef shim_CFPreferencesCopyAppValue(
    CFStringRef key, CFStringRef applicationID) {
    CFStringRef rew = rewrite_app_id(applicationID);
    CFPropertyListRef ret = CFPreferencesCopyAppValue(key, rew ? rew : applicationID);
    if (rew) CFRelease(rew);
    return ret;
}
DYLD_INTERPOSE(shim_CFPreferencesCopyAppValue, CFPreferencesCopyAppValue)

static void shim_CFPreferencesSetAppValue(
    CFStringRef key, CFPropertyListRef value, CFStringRef applicationID) {
    CFStringRef rew = rewrite_app_id(applicationID);
    CFPreferencesSetAppValue(key, value, rew ? rew : applicationID);
    if (rew) CFRelease(rew);
}
DYLD_INTERPOSE(shim_CFPreferencesSetAppValue, CFPreferencesSetAppValue)

static Boolean shim_CFPreferencesAppSynchronize(CFStringRef applicationID) {
    CFStringRef rew = rewrite_app_id(applicationID);
    Boolean ret = CFPreferencesAppSynchronize(rew ? rew : applicationID);
    if (rew) CFRelease(rew);
    return ret;
}
DYLD_INTERPOSE(shim_CFPreferencesAppSynchronize, CFPreferencesAppSynchronize)

static CFPropertyListRef shim_CFPreferencesCopyValue(
    CFStringRef key, CFStringRef applicationID, CFStringRef userName, CFStringRef hostName) {
    CFStringRef rew = rewrite_app_id(applicationID);
    CFPropertyListRef ret = CFPreferencesCopyValue(
        key, rew ? rew : applicationID, userName, hostName);
    if (rew) CFRelease(rew);
    return ret;
}
DYLD_INTERPOSE(shim_CFPreferencesCopyValue, CFPreferencesCopyValue)

static void shim_CFPreferencesSetValue(
    CFStringRef key, CFPropertyListRef value, CFStringRef applicationID,
    CFStringRef userName, CFStringRef hostName) {
    CFStringRef rew = rewrite_app_id(applicationID);
    CFPreferencesSetValue(key, value, rew ? rew : applicationID, userName, hostName);
    if (rew) CFRelease(rew);
}
DYLD_INTERPOSE(shim_CFPreferencesSetValue, CFPreferencesSetValue)

static void shim_CFPreferencesSetMultiple(
    CFDictionaryRef keysToSet, CFArrayRef keysToRemove, CFStringRef applicationID,
    CFStringRef userName, CFStringRef hostName) {
    CFStringRef rew = rewrite_app_id(applicationID);
    CFPreferencesSetMultiple(
        keysToSet, keysToRemove, rew ? rew : applicationID, userName, hostName);
    if (rew) CFRelease(rew);
}
DYLD_INTERPOSE(shim_CFPreferencesSetMultiple, CFPreferencesSetMultiple)

static CFDictionaryRef shim_CFPreferencesCopyMultiple(
    CFArrayRef keysToFetch, CFStringRef applicationID,
    CFStringRef userName, CFStringRef hostName) {
    CFStringRef rew = rewrite_app_id(applicationID);
    CFDictionaryRef ret = CFPreferencesCopyMultiple(
        keysToFetch, rew ? rew : applicationID, userName, hostName);
    if (rew) CFRelease(rew);
    return ret;
}
DYLD_INTERPOSE(shim_CFPreferencesCopyMultiple, CFPreferencesCopyMultiple)

static CFArrayRef shim_CFPreferencesCopyKeyList(
    CFStringRef applicationID, CFStringRef userName, CFStringRef hostName) {
    CFStringRef rew = rewrite_app_id(applicationID);
    CFArrayRef ret = CFPreferencesCopyKeyList(
        rew ? rew : applicationID, userName, hostName);
    if (rew) CFRelease(rew);
    return ret;
}
DYLD_INTERPOSE(shim_CFPreferencesCopyKeyList, CFPreferencesCopyKeyList)

static Boolean shim_CFPreferencesSynchronize(
    CFStringRef applicationID, CFStringRef userName, CFStringRef hostName) {
    CFStringRef rew = rewrite_app_id(applicationID);
    Boolean ret = CFPreferencesSynchronize(
        rew ? rew : applicationID, userName, hostName);
    if (rew) CFRelease(rew);
    return ret;
}
DYLD_INTERPOSE(shim_CFPreferencesSynchronize, CFPreferencesSynchronize)

static Boolean shim_CFPreferencesAppValueIsForced(
    CFStringRef key, CFStringRef applicationID) {
    CFStringRef rew = rewrite_app_id(applicationID);
    Boolean ret = CFPreferencesAppValueIsForced(key, rew ? rew : applicationID);
    if (rew) CFRelease(rew);
    return ret;
}
DYLD_INTERPOSE(shim_CFPreferencesAppValueIsForced, CFPreferencesAppValueIsForced)

static Boolean shim_CFPreferencesGetAppBooleanValue(
    CFStringRef key, CFStringRef applicationID, Boolean *keyExistsAndHasValidFormat) {
    CFStringRef rew = rewrite_app_id(applicationID);
    Boolean ret = CFPreferencesGetAppBooleanValue(
        key, rew ? rew : applicationID, keyExistsAndHasValidFormat);
    if (rew) CFRelease(rew);
    return ret;
}
DYLD_INTERPOSE(shim_CFPreferencesGetAppBooleanValue, CFPreferencesGetAppBooleanValue)

static CFIndex shim_CFPreferencesGetAppIntegerValue(
    CFStringRef key, CFStringRef applicationID, Boolean *keyExistsAndHasValidFormat) {
    CFStringRef rew = rewrite_app_id(applicationID);
    CFIndex ret = CFPreferencesGetAppIntegerValue(
        key, rew ? rew : applicationID, keyExistsAndHasValidFormat);
    if (rew) CFRelease(rew);
    return ret;
}
DYLD_INTERPOSE(shim_CFPreferencesGetAppIntegerValue, CFPreferencesGetAppIntegerValue)

static void shim_CFPreferencesAddSuitePreferencesToApp(
    CFStringRef applicationID, CFStringRef suiteID) {
    CFStringRef rewApp = rewrite_app_id(applicationID);
    CFStringRef rewSuite = rewrite_app_id(suiteID);
    CFPreferencesAddSuitePreferencesToApp(
        rewApp ? rewApp : applicationID, rewSuite ? rewSuite : suiteID);
    if (rewApp) CFRelease(rewApp);
    if (rewSuite) CFRelease(rewSuite);
}
DYLD_INTERPOSE(shim_CFPreferencesAddSuitePreferencesToApp, CFPreferencesAddSuitePreferencesToApp)

static void shim_CFPreferencesRemoveSuitePreferencesFromApp(
    CFStringRef applicationID, CFStringRef suiteID) {
    CFStringRef rewApp = rewrite_app_id(applicationID);
    CFStringRef rewSuite = rewrite_app_id(suiteID);
    CFPreferencesRemoveSuitePreferencesFromApp(
        rewApp ? rewApp : applicationID, rewSuite ? rewSuite : suiteID);
    if (rewApp) CFRelease(rewApp);
    if (rewSuite) CFRelease(rewSuite);
}
DYLD_INTERPOSE(shim_CFPreferencesRemoveSuitePreferencesFromApp, CFPreferencesRemoveSuitePreferencesFromApp)
