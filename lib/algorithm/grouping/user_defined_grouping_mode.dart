import '../../models/student_models.dart';
import '../core/arrange_models.dart';
import 'grouping_mode.dart';

class UserDefinedGroupingMode extends GroupingMode {
  const UserDefinedGroupingMode();

  @override
  List<SeatGroup> buildGroups({
    required List<Student> students,
    required List<SeatPosition> seats,
    required ArrangeConfig config,
  }) {
    if (config.userDefinedGroups.isEmpty) {
      return [
        SeatGroup(groupId: 'all', seats: seats),
      ];
    }

    final seatKeys = seats.map((seat) => '${seat.row}-${seat.col}').toSet();
    final groups = <SeatGroup>[];
    final assignedSeatKeys = <String>{};

    for (final group in config.userDefinedGroups) {
      final validSeats = group.seats.where((seat) {
        final key = '${seat.row}-${seat.col}';
        return seatKeys.contains(key) && !assignedSeatKeys.contains(key);
      }).toList();
      if (validSeats.isEmpty) {
        continue;
      }
      assignedSeatKeys.addAll(
        validSeats.map((seat) => '${seat.row}-${seat.col}'),
      );
      groups.add(SeatGroup(groupId: group.groupId, seats: validSeats));
    }

    final remainingSeats = seats.where((seat) {
      final key = '${seat.row}-${seat.col}';
      return !assignedSeatKeys.contains(key);
    }).toList();
    if (remainingSeats.isNotEmpty) {
      groups.add(SeatGroup(groupId: 'ungrouped', seats: remainingSeats));
    }
    return groups;
  }
}
