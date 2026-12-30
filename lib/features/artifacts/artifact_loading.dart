import 'package:flutter/material.dart';

import '../../core/artifacts/load_retry.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/adaptive.dart';
import '../../ui/icons.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';

/// A state that reads something of an artifact through [loading], which tries again by itself (artifacts.md §11.8).
/// [read] ends in `loading.succeeded()` or `loading.failed(e)`.
mixin LoadRetrying<T extends StatefulWidget> on State<T> {
  late final LoadRetry loading = LoadRetry(read)..addListener(_retryChanged);

  void read();

  void _retryChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    loading.dispose();
    super.dispose();
  }
}

/// A read not done yet: loading while it may still succeed, else what the problem is, with Try again where that helps.
class LoadProblemView extends StatelessWidget {
  const LoadProblemView(this.loading, {super.key, this.icon, this.unknownTitle, this.onRetry});
  final LoadRetry loading;

  /// For [LoadFailure.unknown]: the file was read but can't be shown.
  final IconData? icon;
  final String? unknownTitle;

  /// Tries again some other way than [LoadRetry.retry].
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final problem = loading.problem;
    if (problem == null) {
      final why = loading.waitingOn;
      if (why == null) return const Center(child: Spinner());
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Spinner(),
            const SizedBox(height: 16),
            Semantics(
              liveRegion: true,
              child: Text(
                why == LoadFailure.unreachable ? l.artifactStillConnecting : l.artifactStillTrying,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14, color: context.pal.secondary),
              ),
            ),
          ]),
        ),
      );
    }
    final (IconData glyph, String title, String? body) = switch (problem) {
      LoadFailure.unreachable => (AppIcons.cloudOff, l.artifactUnreachableTitle, l.artifactUnreachableBody),
      LoadFailure.server => (AppIcons.errorOutline, l.artifactServerErrorTitle, l.artifactServerErrorBody),
      LoadFailure.gone => (AppIcons.visibilityOffOutlined, l.artifactUnavailableTitle, l.artifactUnavailableBody),
      LoadFailure.denied => (AppIcons.lockOutline, l.artifactDeniedTitle, null),
      LoadFailure.refused => (AppIcons.block, l.artifactRefusedTitle, l.artifactRefusedBody),
      LoadFailure.unknown => (icon ?? AppIcons.cloudOff, unknownTitle ?? l.artifactLoadFailed, null),
    };
    final retries = problem.passes || problem == LoadFailure.unknown;
    return StateView(
      icon: glyph,
      title: title,
      body: body,
      actionLabel: retries ? l.tryAgain : null,
      onAction: retries ? (onRetry ?? loading.retry) : null,
    );
  }
}
