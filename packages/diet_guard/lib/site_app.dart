/// Whether this is the public browser build at kuhy.duckdns.org/apps/diet-guard/.
///
/// That build has no backend: meals stay in the visitor's own browser, with no
/// desktop mirror, sync, error reporting, Claude, catering or notifications.
/// Set by `scripts/build_site_app.sh`. A const, so the compiler drops what the
/// build cannot use, private URLs included.
library;

/// True only in the public browser build.
const bool siteApp = bool.fromEnvironment('SITE_APP');
