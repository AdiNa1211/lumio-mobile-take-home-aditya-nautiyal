import 'package:flutter/material.dart';

import '../../core/text_direction.dart';
import '../../core/time_format.dart';
import '../../domain/entities/chat_message.dart';
import '../widgets/status_icon.dart';

class MessageBubble extends StatelessWidget {
  const MessageBubble({required this.message, this.onRetry, super.key});

  final ChatMessage message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final mine = message.isMine;
    final bubble = Container(
      constraints: BoxConstraints(
        maxWidth: MediaQuery.sizeOf(context).width * 0.75,
      ),
      margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
      decoration: BoxDecoration(
        color: mine ? scheme.primaryContainer : scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(message.text, textDirection: textDirectionFor(message.text)),
          const SizedBox(height: 2),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                formatBubbleTime(message.time),
                style: Theme.of(context).textTheme.labelSmall,
              ),
              if (mine) ...[
                const SizedBox(width: 4),
                StatusIcon(status: message.status, size: 14),
              ],
            ],
          ),
        ],
      ),
    );
    return Align(
      alignment: mine
          ? AlignmentDirectional.centerEnd
          : AlignmentDirectional.centerStart,
      child: message.canRetry
          ? InkWell(
              onTap: onRetry,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  bubble,
                  Padding(
                    padding: const EdgeInsets.only(right: 12, bottom: 4),
                    child: Text(
                      'Not sent. Tap to retry',
                      style: TextStyle(color: scheme.error, fontSize: 12),
                    ),
                  ),
                ],
              ),
            )
          : bubble,
    );
  }
}
