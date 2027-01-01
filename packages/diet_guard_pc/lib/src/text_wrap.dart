/// Breaks a text into lines, as Python's `textwrap.wrap` does.
library;

final RegExp _pieces = RegExp(r'[^\s-]*[a-zA-Z]{2}-(?=[a-zA-Z]{2})|\S+');

/// [text] in lines of at most [width] signs, each after [indent]. A word with a
/// hyphen may end a line at it.
List<String> wrapText(String text, int width, {String indent = ''}) {
  final lines = <String>[];
  var line = StringBuffer(indent);
  for (final word in text.split(RegExp(r'\s+'))) {
    var space = line.length > indent.length ? ' ' : '';
    for (final match in _pieces.allMatches(word)) {
      final piece = match[0]!;
      if (line.length > indent.length &&
          line.length + space.length + piece.length > width) {
        lines.add('$line');
        line = StringBuffer(indent);
        space = '';
      }
      line.write('$space$piece');
      space = '';
    }
  }
  return [...lines, if (line.length > indent.length) '$line'];
}
