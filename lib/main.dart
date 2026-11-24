import 'package:flutter/material.dart';

import 'src/app.dart';
import 'src/vault/vault_controller.dart';
import 'src/vault/vault_storage.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final storage = await FileVaultStorage.appDefault();
  final controller = VaultController(storage);
  await controller.init();
  runApp(ApiKeychainApp(controller: controller));
}
