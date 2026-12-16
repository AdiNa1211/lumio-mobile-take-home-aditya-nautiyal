import 'package:clock/clock.dart';
import 'package:flutter/material.dart';

import '../../core/text_direction.dart';
import '../../core/time_format.dart';
import '../widgets/status_icon.dart';
import 'conversations_state.dart';

class ConversationTile extends StatelessWidget {
  const ConversationTile({required this.item, required this.onTap, super.key});

  final ConversationItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = item.summary;
    final theme = Theme.of(context);
    final unread = s.unreadCount > 0;
    final preview = s.lastMessageText ?? 'No messages yet';
    return ListTile(
      onTap: onTap,
      leading: CircleAvatar(
        child: Text(item.title.characters.first.toUpperCase()),
      ),
      title: Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Row(
        children: [
          if (s.lastMessageIsMine && s.lastMessageStatus != null) ...[
            StatusIcon(status: s.lastMessageStatus!, size: 14),
            const SizedBox(width: 4),
          ],
          Expanded(
            child: Text(
              preview,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textDirection: textDirectionFor(preview),
              style: unread
                  ? const TextStyle(fontWeight: FontWeight.w600)
                  : null,
            ),
          ),
        ],
      ),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (s.lastActivity != null)
            Text(
              formatListTime(s.lastActivity!, clock.now()),
              style: theme.textTheme.labelSmall?.copyWith(
                color: unread ? theme.colorScheme.primary : null,
              ),
            ),
          const SizedBox(height: 4),
          if (unread)
            Badge(
              key: const Key('unread-badge'),
              label: Text('${s.unreadCount}'),
              backgroundColor: theme.colorScheme.primary,
              textColor: theme.colorScheme.onPrimary,
            )
          else
            const SizedBox(height: 16),
        ],
      ),
    );
  }
}
