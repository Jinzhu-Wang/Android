import '../../models/student_models.dart';
import '../core/arrange_models.dart';
import 'grouping_mode.dart';

class NoGroupingMode extends GroupingMode {
  const NoGroupingMode();

  @override
  List<SeatGroup> buildGroups({
    required List<Student> students,
    required List<SeatPosition> seats,
    required ArrangeConfig config,
  }) {
    return [
      SeatGroup(groupId: 'all', seats: seats),
    ];
  }
}
