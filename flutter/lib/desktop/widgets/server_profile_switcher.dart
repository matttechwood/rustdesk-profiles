// Main-window widget that lets the user keep two independent custom-server
// profiles (A and B) and swap the active one with a single tap.
//
// Storage model (local options, via bind.mainSetOption/mainGetOption):
//   - profile-a-host, profile-a-relay, profile-a-api, profile-a-key
//   - profile-b-host, profile-b-relay, profile-b-api, profile-b-key
//   - active-profile = "a" | "b"  (default "a")
// The "live" keys RustDesk already reads everywhere
// (custom-rendezvous-server, relay-server, api-server, key) are left alone
// as the source of truth -- switching profiles simply shuffles values
// between the live keys and the stashed profile-<x>-* keys.

import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:get/get.dart';

class ServerProfileSwitcher extends StatefulWidget {
  const ServerProfileSwitcher({Key? key}) : super(key: key);

  @override
  State<ServerProfileSwitcher> createState() => _ServerProfileSwitcherState();
}

class _ServerProfileSwitcherState extends State<ServerProfileSwitcher> {
  static const _kActive = 'active-profile';

  // Live (currently-in-use) option keys. These are what the rest of the
  // RustDesk codebase reads, so they must stay as-is.
  static const _liveKeys = <String>[
    'custom-rendezvous-server',
    'relay-server',
    'api-server',
    'key',
  ];

  // Per-profile stash keys, same order as [_liveKeys].
  static const _profileAKeys = <String>[
    'profile-a-host',
    'profile-a-relay',
    'profile-a-api',
    'profile-a-key',
  ];
  static const _profileBKeys = <String>[
    'profile-b-host',
    'profile-b-relay',
    'profile-b-api',
    'profile-b-key',
  ];

  final RxString _active = 'a'.obs;
  final RxBool _busy = false.obs;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    // Seed profile A from the current live config on first launch so that
    // upgraders don't lose their existing server settings.
    final active = await bind.mainGetOption(key: _kActive);
    if (active.isEmpty) {
      final profileAEmpty = await _profileIsEmpty(_profileAKeys);
      if (profileAEmpty) {
        await _copy(_liveKeys, _profileAKeys);
      }
      await bind.mainSetOption(key: _kActive, value: 'a');
      _active.value = 'a';
    } else {
      _active.value = active == 'b' ? 'b' : 'a';
    }
  }

  Future<bool> _profileIsEmpty(List<String> keys) async {
    for (final k in keys) {
      final v = await bind.mainGetOption(key: k);
      if (v.isNotEmpty) return false;
    }
    return true;
  }

  Future<void> _copy(List<String> from, List<String> to) async {
    assert(from.length == to.length);
    for (var i = 0; i < from.length; i++) {
      final v = await bind.mainGetOption(key: from[i]);
      await bind.mainSetOption(key: to[i], value: v);
    }
  }

  Future<void> _switchTo(String target) async {
    if (_busy.value || _active.value == target) return;
    _busy.value = true;
    try {
      final current = _active.value;
      final currentStash = current == 'a' ? _profileAKeys : _profileBKeys;
      final targetStash = target == 'a' ? _profileAKeys : _profileBKeys;

      // Capture the API server before switching so we can detect a change
      // and log out of any stale session (same behavior as setServerConfig
      // in common.dart).
      final oldApi = await bind.mainGetApiServer();

      // Stash the currently-live config into the current profile's slot,
      // then promote the target profile into the live keys.
      await _copy(_liveKeys, currentStash);
      await _copy(targetStash, _liveKeys);
      await bind.mainSetOption(key: _kActive, value: target);
      _active.value = target;

      final newApi = await bind.mainGetApiServer();
      if (oldApi.isNotEmpty && oldApi != newApi && gFFI.userModel.isLogin) {
        gFFI.userModel.logOut(apiServer: oldApi);
      }

      showToast('${translate('Active server profile')}: '
          '${target.toUpperCase()}');
    } catch (e) {
      showToast('Switch failed: $e');
    } finally {
      _busy.value = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final labelColor = Theme.of(context).textTheme.titleLarge?.color;

    Widget segment(String id, String label) {
      return Obx(() {
        final selected = _active.value == id;
        return Expanded(
          child: InkWell(
            onTap: _busy.value ? null : () => _switchTo(id),
            borderRadius: BorderRadius.circular(6),
            child: Container(
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(vertical: 6),
              decoration: BoxDecoration(
                color: selected ? MyTheme.accent : Colors.transparent,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  color: selected
                      ? Colors.white
                      : labelColor?.withOpacity(0.75),
                ),
              ),
            ),
          ),
        );
      });
    }

    return Container(
      margin: const EdgeInsets.fromLTRB(20, 6, 11, 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            translate('Server profile'),
            style: TextStyle(
              fontSize: 11,
              color: labelColor?.withOpacity(0.55),
            ),
          ),
          const SizedBox(height: 4),
          Container(
            height: 30,
            decoration: BoxDecoration(
              color: scheme.background,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: scheme.background),
            ),
            padding: const EdgeInsets.all(2),
            child: Row(
              children: [
                segment('a', '${translate('Profile')} A'),
                const SizedBox(width: 2),
                segment('b', '${translate('Profile')} B'),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
