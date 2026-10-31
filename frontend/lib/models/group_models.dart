class Group {
  final String id;
  final String name;
  final String category;
  final List<String> members;
  final double totalExpense;

  Group({
    required this.id,
    required this.name,
    required this.category,
    required this.members,
    required this.totalExpense,
  });

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Group && runtimeType == other.runtimeType && id == other.id;

  @override
  int get hashCode => id.hashCode;
}