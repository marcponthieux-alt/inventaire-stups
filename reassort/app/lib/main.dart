import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'csv_import.dart';
import 'db.dart';
import 'screens/home_screen.dart';
import 'ui.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Première ouverture : les tiroirs 1, 2 et 3 fournis avec l'application.
  final db = Db.instance;
  if (await db.countRefs() == 0 || await db.meta('seed2') != '1') {
    final data = await rootBundle.load('assets/tiroirs_1_2_3.csv');
    await db.importRefs(parseTiroirCsv(data.buffer.asUint8List())); // met aussi à jour la colonne famille
    await db.setMeta('seed2', '1');
  }
  runApp(const App());
}

class App extends StatelessWidget {
  const App({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Alice Réassort Tiroirs',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: C.pri),
          useMaterial3: true,
          scaffoldBackgroundColor: const Color(0xFFF4F7FA),
        ),
        home: const HomeScreen(),
      );
}
