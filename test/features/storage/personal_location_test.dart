import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vaulton/core/models.dart';

import '../../support/test_harness.dart';

import 'package:vaulton/features/storage/storage_page.dart';

const int _gib = 1024 * 1024 * 1024;

class _PersonalApi extends FakeVaulton {
  _PersonalApi({required this.options, super.roots});

  Json options;
  final List<Json> created = [];
  int shareCalls = 0;

  @override
  Future<Json> personalRootOptions() async => options;

  @override
  Future<Root> createPersonalRoot(Json body) async {
    created.add(body);
    return Root(
      id: 'new-personal',
      name: '${body['name']}',
      userName: 'alice',
      source: {'scheme': 'fs', 'root': '/server/hidden'},
      maxBytes: toInt(body['maxBytes']),
      allocatedBytes: 0,
      freeBytes: toInt(body['maxBytes']),
      isDataAllowed: body['isDataAllowed'] == true,
      isRepoAllowed: body['isRepoAllowed'] == true,
      isOwner: true,
      isPersonal: true,
    );
  }

  @override
  Future<List<Json>> shares(String id) async {
    shareCalls++;
    return const [];
  }
}

void main() {
  testWidgets('personal creation is hidden when the admin policy is disabled', (
    tester,
  ) async {
    final api = _PersonalApi(
      options: const {
        'enabled': false,
        'remainingLocations': 0,
        'remainingBytes': 0,
      },
    );
    await tester.pumpWidget(await pumpTestApp(const StoragePage(), api: api));
    await tester.pumpAndSettle();

    expect(find.text('Create Personal Location'), findsNothing);
    expect(find.text('New Location'), findsOneWidget);
  });

  testWidgets('personal creation clamps capacity and allowed point kinds', (
    tester,
  ) async {
    const twoGib = 2 * _gib;
    final api = _PersonalApi(
      options: const {
        'enabled': true,
        'allowDataPoints': true,
        'allowRepoPoints': false,
        'defaultMaxBytes': 5 * _gib,
        'maxAllowedBytes': 10 * _gib,
        'userTotalMaxBytes': 10 * _gib,
        'remainingBytes': twoGib,
        'maxLocationsPerUser': 2,
        'remainingLocations': 2,
      },
    );
    await tester.pumpWidget(await pumpTestApp(const StoragePage(), api: api));
    await tester.pumpAndSettle();

    expect(find.text('Create Personal Location'), findsOneWidget);
    await tester.tap(find.text('Create Personal Location'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Private to you. Only you can use this location'),
      findsOneWidget,
    );
    expect(find.textContaining('Up to 2.00 GiB'), findsOneWidget);
    expect(find.text('Not allowed by your administrator'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Private Docs');
    await tester.pump();
    final createButton = find.widgetWithText(FilledButton, 'Create Location');
    await tester.ensureVisible(createButton);
    await tester.tap(createButton);
    await tester.pumpAndSettle();

    expect(api.created, hasLength(1));
    expect(api.created.single['name'], 'Private Docs');
    expect(api.created.single['maxBytes'], twoGib);
    expect(api.created.single['isDataAllowed'], isTrue);
    expect(api.created.single['isRepoAllowed'], isFalse);
  });

  testWidgets('personal locations show a badge and hide sharing controls', (
    tester,
  ) async {
    final personal = Root(
      id: 'p1',
      name: 'Private Docs',
      userName: 'alice',
      source: const {'scheme': 'fs', 'root': '/server/secret'},
      maxBytes: 10 * _gib,
      allocatedBytes: 0,
      freeBytes: 10 * _gib,
      isDataAllowed: true,
      isRepoAllowed: false,
      isOwner: true,
      isPersonal: true,
    );
    final api = _PersonalApi(
      options: const {
        'enabled': true,
        'remainingLocations': 2,
        'remainingBytes': 10 * _gib,
      },
      roots: [personal],
    );
    await tester.pumpWidget(await pumpTestApp(const StoragePage(), api: api));
    await tester.pumpAndSettle();

    expect(find.text('Personal'), findsOneWidget);
    await tester.tap(find.text('Private Docs'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'This personal location is private. Only you can use it, and it cannot be shared.',
      ),
      findsOneWidget,
    );
    expect(find.text('Share This Location'), findsNothing);
    expect(find.text('Manage Sharing'), findsNothing);
    expect(api.shareCalls, 0);
  });
}
