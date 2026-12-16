String _two(int n) => n.toString().padLeft(2, '0');

/// "14:05" today, "Mon" this week, otherwise "16/12/26".
String formatListTime(DateTime time, DateTime now) {
  final local = time.toLocal();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(local.year, local.month, local.day);
  final days = today.difference(day).inDays;
  if (days <= 0) return '${_two(local.hour)}:${_two(local.minute)}';
  if (days == 1) return 'Yesterday';
  if (days < 7) {
    const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return names[local.weekday - 1];
  }
  return '${_two(local.day)}/${_two(local.month)}/${_two(local.year % 100)}';
}

String formatBubbleTime(DateTime time) {
  final local = time.toLocal();
  return '${_two(local.hour)}:${_two(local.minute)}';
}
