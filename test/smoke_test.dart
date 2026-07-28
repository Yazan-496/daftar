import 'package:daftar/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('app boots and shows the home screen', (tester) async {
    await tester.pumpWidget(const DaftarApp());

    expect(find.byType(MaterialApp), findsOneWidget);
    expect(find.text('دفتر الحسابات بالليرة السورية الجديد'), findsOneWidget);
    expect(find.text('أهلاً بك'), findsOneWidget);
  });
}
