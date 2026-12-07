import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xpense_split/main.dart';

void main() {
  testWidgets('XpenseSplitApp renders LoginScreen when logged out', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const ProviderScope(child: XpenseSplitApp()));
    await tester.pumpAndSettle();

    expect(find.byType(Image), findsOneWidget);
    expect(find.text('Split expenses effortlessly'), findsOneWidget);
    expect(find.text('Log In'), findsWidgets);
    expect(find.text('Forgot password?'), findsOneWidget);
  });
}
