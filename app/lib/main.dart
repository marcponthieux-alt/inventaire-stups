import 'package:flutter/material.dart';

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
        title: 'Inventaire stupéfiants',
        debugShowCheckedModeBanner: false,
        theme: appTheme(),
        home: const HomeScreen(),
      );
}
