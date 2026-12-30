/// Marks a text that only a screen reader says.
library;

/// Returns [spoken] unchanged. For texts that are never painted and never in a
/// tooltip: the one-word rule does not count them.
String spokenText({required String spoken}) => spoken;
