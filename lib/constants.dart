abstract class Constants {
  /// Dev escape hatch: land guests on the home screen instead of bouncing them
  /// to `/sign-in`, so device/BLE work does not need a Supabase session.
  ///
  /// Honoured in **debug builds only** — the router ANDs this with
  /// [kDebugMode], so a release build always enforces the gate no matter what
  /// this is set to. Every screen that needs a user already degrades to a
  /// `not_signed_in` message, so the app is usable as a guest; anything backed
  /// by Supabase (recent data, binding, analytics) will simply stay empty.
  ///
  /// Set to `false` to get the normal sign-in flow back. `/sign-in` is still
  /// reachable by hand while this is on.
  static const bool skipAuthGate = true;

  /// OAuth *web* client in the `silversole` GCP project — the one the Supabase
  /// Google provider is configured with. Native sign-in asks Google for an ID
  /// token addressed to it, which is what lets Supabase accept the token. Not a
  /// secret.
  ///
  /// Android also needs an *Android* OAuth client in the same project for every
  /// key the app is signed with (package + SHA-1: upload key, debug keystore,
  /// Play app signing key); without the matching one Google refuses with a
  /// configuration error. iOS uses [googleIosClientId] instead.
  ///
  /// Supabase checks a token's audience against its Client IDs list. An
  /// Android token is addressed to this web client, but an iOS token is
  /// addressed to the iOS client, so that list holds both.
  static const String googleWebClientId =
      '350967143148-kodus7fgbnjpvfheqpvhdilad6bq3olg.apps.googleusercontent.com';

  /// OAuth *iOS* client (bundle `com.dongyutech.silversole`) in the same
  /// project. Its reversed form is the URL scheme in `ios/Runner/Info.plist`,
  /// through which Google's sign-in sheet returns to the app. Not a secret.
  static const String googleIosClientId =
      '350967143148-lg2v3gi0satl9uqpmfo77nc84rnb8ett.apps.googleusercontent.com';

  /// Privacy policy (App Store guideline 5.1.1(i)), also entered in App Store
  /// Connect. The site has a Traditional Chinese and an English version.
  static String privacyPolicyUrl(String languageCode) => languageCode == 'zh'
      ? 'https://dongyu.company/products/silversole/privacy/'
      : 'https://dongyu.company/products/silversole/privacy/en/';

  static const String supabaseUrlKey = 'PUBLIC_SUPABASE_URL';
  static const String supabasePublicDefaultKey =
      'PUBLIC_SUPABASE_PUBLISHABLE_DEFAULT_KEY';
  static const String apiLatestReleaseUrl =
      'https://api.github.com/repos/andongni0723/silversole-app/releases/latest';
  static const String latestReleaseUrl =
      'https://github.com/andongni0723/silversole-app/releases/latest';
  static const String releaseDownloadUrl =
      'https://github.com/andongni0723/silversole-app/releases/download';
  static const String appGithubUrl =
      'https://api.github.com/andongni0723/silversole-app';

  /// Base URL for the H5 mini-games loaded in [GameWebViewPage].
  ///
  /// Debug and release both point at the deployed site. Debug used to default
  /// to a local Cocos preview on :7456, which silently broke every game once
  /// the H5 build moved to Cloudflare — the preview server is usually not even
  /// running, so debug builds just opened a dead URL.
  ///
  /// To serve the games from your machine instead (repo: `silversole-little-
  /// games-html-demo`, `./serve.sh`), point this at it for that run:
  ///
  ///     adb reverse tcp:8080 tcp:8080          # once per USB session
  ///     flutter run --dart-define=GAME_URL=http://localhost:8080/
  ///
  /// `--dart-define` is baked in at launch — a hot restart will not pick up a
  /// change to it.
  ///
  /// Keep the trailing slash — `GameEntry.url` builds `'${gameUrl}game/<slug>/'`.
  static const String _gameUrlOverride = String.fromEnvironment('GAME_URL');
  static String get gameUrl => _gameUrlOverride.isNotEmpty
      ? _gameUrlOverride
      : 'https://h5.silversole.dongyu.company/';

  /// Which backend the friends feature talks to: `supabase` once
  /// `supabase/migrations/20261019120000_friends.sql` is applied, otherwise
  /// in-memory demo data (and release builds hide friends altogether — see
  /// `friendsEnabledProvider`).
  ///
  ///     flutter run --dart-define=FRIENDS_BACKEND=supabase
  static const String friendsBackend = String.fromEnvironment(
    'FRIENDS_BACKEND',
  );
  static const bool friendsOnSupabase = friendsBackend == 'supabase';

  /// Whether the 銀足樂齡 mode asks the server who has the role. Off until
  /// `supabase/migrations/20261113120000_active_aging.sql` is applied; off means
  /// nobody has it, so neither the entry nor `features.activeAging` ever shows.
  ///
  ///     flutter run --dart-define=ACTIVE_AGING_BACKEND=supabase
  static const String activeAgingBackend = String.fromEnvironment(
    'ACTIVE_AGING_BACKEND',
  );
  static const bool activeAgingOnSupabase = activeAgingBackend == 'supabase';

  /// Whether the 銀足照護站 (caregivers of a care organisation see the daily
  /// walking totals of residents who agreed) talks to the server. Off until
  /// `supabase/migrations/20261202150000_care_station.sql` is applied; off
  /// means nobody is a caregiver and nothing is ever uploaded (debug builds
  /// use in-memory demo data, see `careEnabledProvider`).
  ///
  ///     flutter run --dart-define=CARE_BACKEND=supabase
  static const String careBackend = String.fromEnvironment('CARE_BACKEND');
  static const bool careOnSupabase = careBackend == 'supabase';

  /// Whether the gait tab shows the wearer's own figures instead of the
  /// sample page. On in release builds since 2026-11-17 (the product owner's
  /// call, before the calibration in
  /// `docs/superpowers/specs/2026-10-31-daily-gait-design.md` §7.2 was run): the
  /// page then shows a "still being tuned" banner. Debug builds are always on
  /// (see `realGaitEnabledProvider`).
  ///
  ///     flutter run --release --dart-define=REAL_GAIT=on
  static const bool realGait = String.fromEnvironment('REAL_GAIT') == 'on';

  /// Whether the AI weekly sentence on the gait tab (and its consent page and
  /// Settings switch) exists. Only the weekly sentence: the daily missions are
  /// picked on the phone by the AI coach and never use the server or a language
  /// model. The name is from when they did. Off by default, debug builds
  /// included; with it off nothing about AI shows and the server is not called.
  ///
  ///     flutter run --dart-define=AI_MISSIONS=on
  static const bool aiMissions = String.fromEnvironment('AI_MISSIONS') == 'on';
}
