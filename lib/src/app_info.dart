/// Facts about the app, shown under Settings > About.
abstract final class AppInfo {
  static const name = 'API Keychain';

  static const repositoryUrl = 'https://github.com/ChoiceZero/api-keychain';

  /// The release version, such as 0.0.3 or the pre-release 0.0.3.1. The
  /// release workflows set it with `--dart-define=APP_VERSION=<version>`;
  /// it is empty in local builds.
  static const version = String.fromEnvironment('APP_VERSION');

  static const versionLabel = version == ''
      ? 'Development build'
      : 'Version $version';
}
