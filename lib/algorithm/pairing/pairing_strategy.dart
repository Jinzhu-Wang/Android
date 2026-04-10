import '../../models/student_models.dart';
import '../core/arrange_models.dart';
import '../core/constraint_models.dart';

abstract class PairingStrategy {
  const PairingStrategy();

  ArrangeDraft arrange({
    required List<StudentProfile> students,
    required List<SeatGroup> groups,
    required List<SeatingAssignment> lockedAssignments,
    required ArrangeConfig config,
    required Map<String, String> fixedSeatStudentMap,
    required List<StudentPairConstraint> pairConstraints,
  });
}
