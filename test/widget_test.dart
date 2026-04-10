// This is a basic Flutter widget test.
//
// To perform an interaction with a widget in your test, use the WidgetTester
// utility in the flutter_test package. For example, you can send tap and scroll
// gestures. You can also use WidgetTester to find child widgets in the widget
// tree, read text, and verify that the values of widget properties are correct.

import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_seat_planner/main.dart';

void main() {
  testWidgets('Home page renders primary actions', (WidgetTester tester) async {
    await tester.pumpWidget(const SeatPlannerApp());

    expect(find.text('智能排座助手'), findsOneWidget);
    expect(find.text('导入 Excel'), findsOneWidget);
    expect(find.text('自动排座'), findsOneWidget);
  });
}
