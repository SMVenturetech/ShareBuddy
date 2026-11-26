import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:share_buddy/main.dart';

void main() {
  testWidgets('ShareBuddyApp renders LoginScreen when logged out', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const ProviderScope(child: ShareBuddyApp()));
    await tester.pumpAndSettle();

    expect(find.text('ShareBuddy'), findsOneWidget);
    expect(find.text('Log In'), findsWidgets);
  });
}
