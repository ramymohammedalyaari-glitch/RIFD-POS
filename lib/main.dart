import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'core/database/database.dart';
import 'features/pos/data/pos_repository.dart';
import 'features/pos/presentation/pos_screen.dart';

final repoProvider = Provider((ref) {
  final db = AppDb();
  ref.onDispose(db.close);
  return PosRepository(db);
});

void main() => runApp(const ProviderScope(child: RifdApp()));

class RifdApp extends ConsumerWidget {
  const RifdApp({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => MaterialApp(
        title: 'رِفد',
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: ThemeData(colorSchemeSeed: const Color(0xFF0F6B5C)),
        home: PosScreen(ref.watch(repoProvider)),
      );
}
