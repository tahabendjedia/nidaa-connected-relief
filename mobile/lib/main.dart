import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'app/mesh_sos_service.dart';
import 'app/scope.dart';
import 'app/sos_service.dart';
import 'ui/screens/first_run.dart';
import 'ui/screens/home.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // The real phone logic: sealing, the local queue, Bluetooth relay, upload
  // and receipts. Tests use DemoSosService instead.
  runApp(NidaaApp(service: await MeshSosService.create()));
}

class NidaaApp extends StatelessWidget {
  const NidaaApp({super.key, required this.service});

  final SosService service;

  @override
  Widget build(BuildContext context) {
    return ServiceScope(
      service: service,
      child: MaterialApp(
        title: 'نداء',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: const _Root(),
      ),
    );
  }
}

/// First run once, then always the home screen with the SOS button.
class _Root extends StatelessWidget {
  const _Root();

  @override
  Widget build(BuildContext context) =>
      ServiceScope.of(context).onboarded ? const HomeScreen() : const FirstRunScreen();
}
