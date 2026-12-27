import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/models.dart';
import '../../core/vaulton.dart';
import '../../core/util.dart';
import '../../core/widgets.dart';

part 'configuration_tab_state.dart';

class ConfigurationTab extends ConsumerStatefulWidget {
  const ConfigurationTab({super.key});
  @override
  ConsumerState<ConfigurationTab> createState() => _ConfigurationTabState();
}

class ConfigurationPage extends StatelessWidget {
  const ConfigurationPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Server Settings')),
    body: const ConfigurationTab(),
  );
}
