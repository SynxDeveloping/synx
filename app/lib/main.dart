import 'package:flutter/material.dart';

import 'app.dart';
import 'core/app_controller.dart';

/// Punkt startowy SYNX.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final controller = AppController();
  runApp(SynxApp(controller: controller));
  await controller.init();
}
