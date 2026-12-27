/// Days and months as the viewer's language writes them.
library;

import 'words.dart';

const _days = [
  'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', //
  'Sunday',
];

const _months = [
  'January', 'February', 'March', 'April', 'May', 'June', 'July', //
  'August', 'September', 'October', 'November', 'December',
];

/// "Monday" for 1.
String dayName(int weekday) => tr(_days[weekday - 1]);

/// "Mon" for 1.
String shortDayName(int weekday) => tr(_days[weekday - 1].substring(0, 3));

/// "January" for 1, standing by itself.
String monthName(int month) => tr(_months[month - 1]);

/// "Jan" for 1, standing by itself.
String shortMonthName(int month) => trAs('short', _short(month));

/// "24 December".
String dayAndMonth(DateTime day) => tr('{day} {month}', {
  'day': day.day,
  'month': trAs('date', _months[day.month - 1]),
});

/// "24 Dec".
String shortDayAndMonth(DateTime day) => trAs('short', '{day} {month}', {
  'day': day.day,
  'month': trAs('date', _short(day.month)),
});

/// "24 December 2026".
String fullDate(DateTime day) => tr('{day} {month} {year}', {
  'day': day.day,
  'month': trAs('date', _months[day.month - 1]),
  'year': day.year,
});

/// "24 Dec 2026".
String shortDate(DateTime day) => trAs('short', '{day} {month} {year}', {
  'day': day.day,
  'month': trAs('date', _short(day.month)),
  'year': day.year,
});

/// "January 2027", or "Jan 2027" when [short].
String monthOfYear(int year, int month, {bool short = false}) => tr(
  '{month} {year}',
  {'month': short ? shortMonthName(month) : monthName(month), 'year': year},
);

/// "January 2027" after "Comes in".
String inMonth(int year, int month) => trAs('in', '{month} {year}', {
  'month': trAs('in', _months[month - 1]),
  'year': year,
});

/// "From January".
String fromMonth(int month) =>
    tr('From {month}', {'month': trAs('date', _months[month - 1])});

/// "Wednesday 6 January" after "From" and "since".
String fromDay(DateTime day) => trAs('from', '{weekday} {day}', {
  'weekday': trAs('from', _days[day.weekday - 1]),
  'day': dayAndMonth(day),
});

/// "on Monday night".
String onNight(int weekday) =>
    tr('on {weekday} night', {'weekday': trAs('from', _days[weekday - 1])});

String _short(int month) => _months[month - 1].substring(0, 3);

/// "18:05".
String clockTime(DateTime at) =>
    '${'${at.hour}'.padLeft(2, '0')}:${'${at.minute}'.padLeft(2, '0')}';
