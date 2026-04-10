import '../../models/student_models.dart';
import '../core/arrange_models.dart';

abstract class GroupingMode {
  const GroupingMode();

  List<SeatGroup> buildGroups({
    required List<Student> students,
    required List<SeatPosition> seats,
    required ArrangeConfig config,
  });
}
