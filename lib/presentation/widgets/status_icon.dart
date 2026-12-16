import 'package:flutter/material.dart';

import '../../domain/entities/message_status.dart';

/// Clock, one tick, two ticks, blue ticks, or red if it failed.
class StatusIcon extends StatelessWidget {
  const StatusIcon({required this.status, this.size = 16, super.key});

  final MessageStatus status;
  final double size;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final (icon, color, label) = switch (status) {
      MessageStatus.pending => (Icons.schedule, muted, 'Sending'),
      MessageStatus.sent => (Icons.done, muted, 'Sent'),
      MessageStatus.delivered => (Icons.done_all, muted, 'Delivered'),
      MessageStatus.read => (Icons.done_all, Colors.lightBlue, 'Read'),
      MessageStatus.failed => (
        Icons.error_outline,
        Theme.of(context).colorScheme.error,
        'Failed',
      ),
    };
    return Icon(icon, size: size, color: color, semanticLabel: label);
  }
}
