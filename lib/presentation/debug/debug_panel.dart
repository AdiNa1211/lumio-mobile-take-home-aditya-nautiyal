import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'debug_cubit.dart';

/// Lives outside the Navigator, so chips instead of a dropdown (no overlay here).
class DebugPanel extends StatelessWidget {
  const DebugPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<DebugCubit>();
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surfaceContainer,
      child: SafeArea(
        top: false,
        child: BlocBuilder<DebugCubit, DebugState>(
          builder: (context, s) => Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                InkWell(
                  onTap: cubit.toggleExpanded,
                  child: Row(
                    children: [
                      Icon(
                        s.online ? Icons.wifi : Icons.wifi_off,
                        size: 16,
                        color: s.online
                            ? Colors.green
                            : theme.colorScheme.error,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          s.stats,
                          key: const Key('debug-stats'),
                          style: theme.textTheme.labelSmall,
                        ),
                      ),
                      Icon(
                        s.expanded ? Icons.expand_more : Icons.expand_less,
                        size: 18,
                      ),
                    ],
                  ),
                ),
                if (s.expanded) ...[
                  if (s.device != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2, left: 22),
                      child: Text(
                        s.device!,
                        key: const Key('debug-device'),
                        style: theme.textTheme.labelSmall,
                      ),
                    ),
                  Wrap(
                    spacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text('Online'),
                          Switch(value: s.online, onChanged: cubit.setOnline),
                        ],
                      ),
                      OutlinedButton(
                        onPressed: cubit.expireToken,
                        child: const Text('Expire token'),
                      ),
                      OutlinedButton(
                        onPressed: cubit.revokeRefreshToken,
                        child: const Text('Revoke refresh token'),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      for (final id in cubit.conversationIds)
                        ChoiceChip(
                          label: Text(id),
                          selected: s.selected == id,
                          onSelected: (_) => cubit.select(id),
                          visualDensity: VisualDensity.compact,
                        ),
                      FilledButton.tonal(
                        onPressed: cubit.peerSends,
                        child: const Text('Peer sends a message'),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
