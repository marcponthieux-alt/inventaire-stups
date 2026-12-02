import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'db.dart';
import 'screens/home_screen.dart';
import 'sync.dart';
import 'ui.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Prefs.init();
  await LocalDb.instance.db;
  runApp(const InventaireApp());
}

class InventaireApp extends StatelessWidget {
  const InventaireApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Alice Inventaire Stupéfiants',
        debugShowCheckedModeBanner: false,
        theme: appTheme(),
        locale: const Locale('fr', 'FR'),
        supportedLocales: const [Locale('fr', 'FR')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: const HomeScreen(),
      );
}
