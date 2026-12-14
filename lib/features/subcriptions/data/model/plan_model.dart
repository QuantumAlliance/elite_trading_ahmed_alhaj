/// One cell of the plan comparison table.
///
/// [text] is used for values that aren't a yes/no (signals per day, support
/// tier); otherwise the cell renders a tick or a cross based on [included].
class PlanComparisonCell {
  final bool included;
  final String? text;

  const PlanComparisonCell({required this.included, this.text});
}

class PlanComparisonRow {
  final String label;
  final List<PlanComparisonCell> cells;

  const PlanComparisonRow(this.label, this.cells);
}
