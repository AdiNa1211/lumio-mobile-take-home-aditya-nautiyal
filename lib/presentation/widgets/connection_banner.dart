import 'package:flutter/material.dart';

import '../../domain/entities/connection_status.dart';

/// Small strip under the app bar. Hidden when we're online.
class ConnectionBanner extends StatelessWidget {
  const ConnectionBanner({required this.status, super.key});

  final ConnectionStatus status;

  @override
  Widget build(BuildContext context) {
    final label = switch (status) {
      ConnectionStatus.online || ConnectionStatus.stopped => null,
      ConnectionStatus.connecting => 'Connecting…',
      ConnectionStatus.waitingToRetry => 'Offline. Retrying…',
    };
    return AnimatedSize(
      duration: const Duration(milliseconds: 200),
      child: label == null
          ? const SizedBox(width: double.infinity)
          : Container(
              width: double.infinity,
              color: Theme.of(context).colorScheme.secondaryContainer,
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.labelMedium,
              ),
            ),
    );
  }
}
