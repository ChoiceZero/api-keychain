import 'package:flutter/material.dart';

import '../vault/api_key_entry.dart';

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// A calendar date as the entry stores it: UTC midnight of that day.
DateTime dateOnly(DateTime d) => DateTime.utc(d.year, d.month, d.day);

/// Today's local date as a [dateOnly] value.
DateTime today() => dateOnly(DateTime.now());

/// E.g. `12 Mar 2027`, for a [dateOnly] value.
String formatDate(DateTime d) => '${d.day} ${_months[d.month - 1]} ${d.year}';

/// Days from today until [d] (negative once it is past).
int daysUntil(DateTime d) => dateOnly(d).difference(today()).inDays;

/// E.g. `in 3 days`, `today`, `2 days ago`.
String relativeDays(DateTime d) {
  final days = daysUntil(d);
  String n(int v) => v == 1 ? '1 day' : '$v days';
  if (days == 0) return 'today';
  return days > 0 ? 'in ${n(days)}' : '${n(-days)} ago';
}

/// How close a date is, for coloring it.
enum DateUrgency { none, soon, due }

/// [DateUrgency.soon] within a week, [DateUrgency.due] on or after the day.
DateUrgency urgencyOf(DateTime? d) {
  if (d == null) return DateUrgency.none;
  final days = daysUntil(d);
  if (days <= 0) return DateUrgency.due;
  if (days <= 7) return DateUrgency.soon;
  return DateUrgency.none;
}

Color? urgencyColor(ColorScheme scheme, DateUrgency u) => switch (u) {
  DateUrgency.none => null,
  DateUrgency.soon => scheme.tertiary,
  DateUrgency.due => scheme.error,
};

/// The most pressing date notice for [entry], or null if nothing is close.
(String, DateUrgency)? entryNotice(ApiKeyEntry entry) {
  final expires = entry.expiresAt;
  final delete = entry.deleteAt;
  final e = urgencyOf(expires);
  final d = urgencyOf(delete);
  if (e == DateUrgency.due) {
    return (daysUntil(expires!) < 0 ? 'Expired' : 'Expires today', e);
  }
  if (d == DateUrgency.due) return ('Due for deletion', d);
  if (e == DateUrgency.soon) return ('Expires ${relativeDays(expires!)}', e);
  if (d == DateUrgency.soon) return ('Delete ${relativeDays(delete!)}', d);
  return null;
}
