import '../api/api_client.dart';

/// Whether the deployment lets the app play a Computer's video (`GET /runtime-config` `computerViewer.appVideo`, the
/// remote switch of mobile-computer-viewer.md §7.1). Read each time watching starts, so an app left open picks up a
/// change at its next Watch; a failed read means screenshots.
class ComputerVideoAvailability {
  ComputerVideoAvailability._();

  static Future<bool> of(ApiClient client) async {
    try {
      return (await client.runtimeConfig()).computerAppVideo;
    } catch (_) {
      return false;
    }
  }
}
