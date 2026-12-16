import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../mcp/mcp_auth.dart';
import '../mcp/mcp_network.dart';
import '../mcp/mcp_server_manager.dart';
import '../mcp/mcp_settings.dart';
import 'osci_settings_panel.dart' show settingsPanelWidth;
import 'section_frame.dart';

/// Opens the MCP server configuration dialog.
Future<void> showMcpConfigurationDialog(
  BuildContext context,
  McpServerManager manager,
) {
  return showDialog<void>(
    context: context,
    builder: (_) => McpConfigurationDialog(manager: manager),
  );
}

/// Settings UI for the MCP server: lifecycle, port, tokens and activity.
class McpConfigurationDialog extends StatefulWidget {
  const McpConfigurationDialog({
    super.key,
    required this.manager,
    this.interfaceLoader,
  });

  final McpServerManager manager;

  /// Loads the private network interfaces offered for LAN binding.
  final Future<List<McpLanInterface>> Function()? interfaceLoader;

  @override
  State<McpConfigurationDialog> createState() => _McpConfigurationDialogState();
}

class _McpConfigurationDialogState extends State<McpConfigurationDialog> {
  late final TextEditingController _portController;
  late final TextEditingController _rateLimitController;
  bool _enabled = false;
  String? _formError;
  CreatedMcpToken? _createdToken;
  String? _copiedMessage;
  List<McpLanInterface> _lanInterfaces = const [];
  Future<void>? _interfaceLoad;

  McpServerManager get _manager => widget.manager;

  @override
  void initState() {
    super.initState();
    _enabled = _manager.settings.enabled;
    _portController = TextEditingController(text: '${_manager.settings.port}');
    _rateLimitController = TextEditingController(
      text: '${_manager.settings.rateLimitPerMinute}',
    );
    _interfaceLoad = _loadLanInterfaces();
    _manager.addListener(_refresh);
    _manager.tokens.addListener(_refresh);
    _manager.activityLog.addListener(_refresh);
  }

  Future<void> _loadLanInterfaces() async {
    final loader = widget.interfaceLoader ?? listPrivateLanInterfaces;
    List<McpLanInterface> interfaces;
    try {
      interfaces = await loader();
    } catch (_) {
      interfaces = const [];
    }
    if (!mounted) return;
    setState(() => _lanInterfaces = interfaces);
  }

  @override
  void dispose() {
    _manager.removeListener(_refresh);
    _manager.tokens.removeListener(_refresh);
    _manager.activityLog.removeListener(_refresh);
    _portController.dispose();
    _rateLimitController.dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  Future<void> _setEnabled(bool value) async {
    setState(() {
      _enabled = value;
      _formError = null;
    });
    await _manager.updateSettings(_manager.settings.copyWith(enabled: value));
  }

  Future<void> _applyPort() async {
    final port = int.tryParse(_portController.text.trim());
    if (port == null || port < 1024 || port > 65535) {
      setState(() {
        _formError = 'The port must be between 1024 and 65535.';
      });
      return;
    }
    setState(() => _formError = null);
    await _manager.updateSettings(_manager.settings.copyWith(port: port));
  }

  Future<void> _applyRateLimit() async {
    final raw = int.tryParse(_rateLimitController.text.trim());
    if (raw == null ||
        raw < McpSettings.minRateLimitPerMinute ||
        raw > McpSettings.maxRateLimitPerMinute) {
      setState(() {
        _formError =
            'The rate limit must be between '
            '${McpSettings.minRateLimitPerMinute} and '
            '${McpSettings.maxRateLimitPerMinute} requests per minute.';
      });
      return;
    }
    setState(() => _formError = null);
    await _manager.updateSettings(
      _manager.settings.copyWith(rateLimitPerMinute: raw),
    );
  }

  Future<void> _setLanEnabled(bool enabled) async {
    if (!enabled) {
      setState(() => _formError = null);
      await _manager.updateSettings(
        _manager.settings.copyWith(
          bindAddress: McpSettings.loopbackAddress,
          lanAccess: false,
        ),
      );
      return;
    }
    await _interfaceLoad;
    if (!mounted) return;
    final current = _manager.settings.bindAddress;
    String? address;
    if (McpNetworkAddresses.isPrivate(current)) {
      address = current;
    } else if (_lanInterfaces.isNotEmpty) {
      address = _lanInterfaces.first.address;
    }
    if (address == null) {
      setState(() {
        _formError = 'No private network interface is available.';
      });
      return;
    }
    setState(() => _formError = null);
    await _manager.updateSettings(
      _manager.settings.copyWith(bindAddress: address, lanAccess: true),
    );
  }

  Future<void> _selectLanInterface(String? address) async {
    if (address == null) return;
    setState(() => _formError = null);
    await _manager.updateSettings(
      _manager.settings.copyWith(bindAddress: address, lanAccess: true),
    );
  }

  Future<void> _showCreateTokenDialog() async {
    final result = await showDialog<_TokenDraft>(
      context: context,
      builder: (_) => const _CreateTokenDialog(),
    );
    if (result == null) return;
    try {
      final created = await _manager.createToken(
        label: result.label,
        scopes: result.scopes,
      );
      setState(() {
        _createdToken = created;
        _copiedMessage = null;
        _formError = null;
      });
    } catch (error) {
      setState(() => _formError = '$error');
    }
  }

  Future<void> _copyToken() async {
    final token = _createdToken;
    if (token == null) return;
    await Clipboard.setData(ClipboardData(text: token.token));
    if (mounted) setState(() => _copiedMessage = 'Copied to clipboard');
  }

  Future<void> _revoke(McpTokenRecord token) async {
    await _manager.revokeToken(token.id);
    if (_createdToken?.record.id == token.id) {
      setState(() => _createdToken = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final manager = _manager;
    final status = manager.status;
    return Dialog(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.all(24),
      child: Container(
        key: const ValueKey('mcp-configuration-panel'),
        width: settingsPanelWidth,
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height - 120,
        ),
        decoration: BoxDecoration(
          color: const Color(0xFF1E1E1E).withValues(alpha: 0.95),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.cyanAccent, width: 1.5),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.5),
              blurRadius: 20,
              spreadRadius: 5,
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: const BoxDecoration(
                color: Color(0xFF252525),
                borderRadius: BorderRadius.only(
                  topLeft: Radius.circular(16),
                  topRight: Radius.circular(16),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.hub, color: Colors.cyanAccent, size: 20),
                      SizedBox(width: 8),
                      Text(
                        'MCP Configuration',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                  IconButton(
                    icon: const Icon(
                      Icons.close,
                      color: Colors.white60,
                      size: 20,
                    ),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    onPressed: () => Navigator.of(context).pop(),
                    tooltip: 'Close',
                  ),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_createdToken != null) ...[
                      _buildNewTokenSection(_createdToken!),
                      const SizedBox(height: 16),
                    ],
                    _buildServerSection(status),
                    const SizedBox(height: 16),
                    _buildTokensSection(),
                    const SizedBox(height: 16),
                    _buildSessionsSection(),
                    const SizedBox(height: 16),
                    _buildActivitySection(),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildServerSection(McpServerStatus status) {
    final manager = _manager;
    final statusColor = switch (status) {
      McpServerStatus.running => Colors.greenAccent,
      McpServerStatus.stopped => Colors.white60,
      McpServerStatus.error => Colors.redAccent,
    };
    final statusLabel = switch (status) {
      McpServerStatus.running => 'Running',
      McpServerStatus.stopped => 'Stopped',
      McpServerStatus.error => 'Error',
    };
    return _section(
      title: 'Server',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.circle, size: 10, color: statusColor),
              const SizedBox(width: 8),
              Text(
                statusLabel,
                style: TextStyle(
                  color: statusColor,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const Spacer(),
              if (status == McpServerStatus.running)
                Expanded(
                  child: Text(
                    manager.endpointUrl,
                    textAlign: TextAlign.right,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white70, fontSize: 12),
                  ),
                ),
            ],
          ),
          if (manager.lastError != null) ...[
            const SizedBox(height: 8),
            Text(
              manager.lastError!,
              style: const TextStyle(color: Colors.redAccent, fontSize: 12),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Enable MCP server',
                  style: TextStyle(color: Colors.white70),
                ),
              ),
              Transform.scale(
                scale: 0.7,
                child: Switch(
                  key: const ValueKey('mcp-enable-switch'),
                  value: _enabled,
                  onChanged: _setEnabled,
                  activeThumbColor: Colors.cyanAccent,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('mcp-port-field'),
                  controller: _portController,
                  keyboardType: TextInputType.number,
                  decoration: _fieldDecoration('Port'),
                  style: const TextStyle(color: Colors.white, fontSize: 14),
                ),
              ),
              const SizedBox(width: 10),
              _actionButton(
                label: 'Apply port',
                icon: Icons.check,
                onPressed: _applyPort,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('mcp-rate-limit-field'),
                  controller: _rateLimitController,
                  keyboardType: TextInputType.number,
                  decoration: _fieldDecoration(
                    'Rate limit (requests/min/token)',
                  ),
                  style: const TextStyle(color: Colors.white, fontSize: 14),
                ),
              ),
              const SizedBox(width: 10),
              _actionButton(
                label: 'Apply limit',
                icon: Icons.check,
                onPressed: _applyRateLimit,
              ),
            ],
          ),
          if (_formError != null) ...[
            const SizedBox(height: 8),
            Text(
              _formError!,
              style: const TextStyle(color: Colors.redAccent, fontSize: 12),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Allow LAN access (TLS)',
                  style: TextStyle(color: Colors.white70),
                ),
              ),
              Transform.scale(
                scale: 0.7,
                child: Switch(
                  key: const ValueKey('mcp-lan-switch'),
                  value: _lanEnabled,
                  onChanged: _setLanEnabled,
                  activeThumbColor: Colors.cyanAccent,
                ),
              ),
            ],
          ),
          if (_lanEnabled) ...[
            const SizedBox(height: 8),
            _buildInterfaceField(),
          ],
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  _transportSummary(),
                  style: const TextStyle(color: Colors.white60, fontSize: 12),
                ),
              ),
              const SizedBox(width: 10),
              _actionButton(
                label: status == McpServerStatus.running ? 'Stop' : 'Start',
                icon: status == McpServerStatus.running
                    ? Icons.stop
                    : Icons.play_arrow,
                onPressed: status == McpServerStatus.running
                    ? () => _manager.updateSettings(
                        _manager.settings.copyWith(enabled: false),
                      )
                    : () => _manager.updateSettings(
                        _manager.settings.copyWith(enabled: true),
                      ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  bool get _lanEnabled =>
      _manager.settings.lanAccess && _manager.settings.isLan;

  String _transportSummary() {
    if (!_manager.usesTls) {
      return 'Transport: Streamable HTTP\n'
          'Bind address: ${McpSettings.loopbackAddress} (localhost)';
    }
    final fingerprint = _manager.tlsFingerprint;
    return 'Transport: Streamable HTTPS (TLS)\n'
        'Bind address: ${_manager.settings.bindAddress}\n'
        'Self-signed certificate SHA-256:\n'
        '${fingerprint ?? 'created when the server starts'}\n'
        'Other devices must trust this self-signed certificate.';
  }

  Widget _buildInterfaceField() {
    final current = _manager.settings.bindAddress;
    final items = <McpLanInterface>[
      ..._lanInterfaces,
      if (!_lanInterfaces.any((interface) => interface.address == current))
        McpLanInterface(name: 'Configured', address: current),
    ];
    final selected = items.any((item) => item.address == current)
        ? current
        : items.first.address;
    return DropdownButtonFormField<String>(
      key: const ValueKey('mcp-lan-interface-field'),
      initialValue: selected,
      dropdownColor: const Color(0xFF1E1E1E),
      decoration: _fieldDecoration('Network interface'),
      style: const TextStyle(color: Colors.white, fontSize: 14),
      items: [
        for (final item in items)
          DropdownMenuItem<String>(
            value: item.address,
            child: Text(item.label, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: _selectLanInterface,
    );
  }

  Widget _buildNewTokenSection(CreatedMcpToken created) {
    return _section(
      title: 'New token',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Copy this token now. It is shown only once and cannot be '
            'displayed again.',
            style: TextStyle(color: Colors.orangeAccent, fontSize: 12),
          ),
          const SizedBox(height: 8),
          SelectableText(
            created.token,
            style: const TextStyle(
              color: Colors.white,
              fontFamily: 'monospace',
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _actionButton(
                label: 'Copy token',
                icon: Icons.copy,
                onPressed: _copyToken,
              ),
              if (_copiedMessage != null) ...[
                const SizedBox(width: 10),
                Text(
                  _copiedMessage!,
                  style: const TextStyle(
                    color: Colors.greenAccent,
                    fontSize: 12,
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTokensSection() {
    final records = _manager.tokens.records;
    return _section(
      title: 'Authentication',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  records.isEmpty
                      ? 'No tokens. Create one for each MCP client.'
                      : 'Tokens are stored as salted hashes. A token must be '
                            'configured in the MCP client as a bearer token.',
                  style: const TextStyle(color: Colors.white60, fontSize: 12),
                ),
              ),
              const SizedBox(width: 10),
              _actionButton(
                label: 'Create token',
                icon: Icons.add,
                onPressed: _showCreateTokenDialog,
              ),
            ],
          ),
          for (final record in records) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        record.label.isEmpty
                            ? record.displayPrefix
                            : record.label,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        '${record.displayPrefix}… · '
                        '${record.scopes.map((scope) => scope.wireName).join(', ')}',
                        style: const TextStyle(
                          color: Colors.white60,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
                _actionButton(
                  label: 'Revoke',
                  icon: Icons.delete_outline,
                  onPressed: () => _revoke(record),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSessionsSection() {
    final sessions = _manager.sessions;
    return _section(
      title: 'Connected clients',
      child: sessions.isEmpty
          ? const Text(
              'No active clients.',
              style: TextStyle(color: Colors.white60, fontSize: 12),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final session in sessions)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      '${session.clientLabel} · token ${session.tokenId}'
                      '${session.remoteAddress != null ? ' · ${session.remoteAddress}' : ''} · '
                      'last activity '
                      '${session.lastActivityAt.toLocal().toIso8601String()}',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                      ),
                    ),
                  ),
              ],
            ),
    );
  }

  Widget _buildActivitySection() {
    final entries = _manager.activityLog.entries.take(12).toList();
    return _section(
      title: 'Activity',
      child: entries.isEmpty
          ? const Text(
              'No MCP activity yet.',
              style: TextStyle(color: Colors.white60, fontSize: 12),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final entry in entries)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: Text(
                      '${entry.timestamp.toLocal().toIso8601String().substring(11, 19)} '
                      '${entry.summary()}',
                      style: TextStyle(
                        color: entry.success
                            ? Colors.white70
                            : Colors.redAccent,
                        fontSize: 11,
                      ),
                    ),
                  ),
              ],
            ),
    );
  }

  Widget _actionButton({
    required String label,
    required IconData icon,
    required VoidCallback onPressed,
  }) {
    return OutlinedButton.icon(
      style: _outlinedButtonStyle(),
      onPressed: onPressed,
      icon: Icon(icon, size: 18),
      label: Text(
        label.toUpperCase(),
        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
      ),
    );
  }
}

Widget _section({required String title, required Widget child}) => SectionFrame(
  title: title,
  surfaceColor: const Color(0xFF181818),
  borderColor: Colors.white24,
  child: child,
);

InputDecoration _fieldDecoration(String label) => InputDecoration(
  labelText: label,
  floatingLabelBehavior: FloatingLabelBehavior.always,
  labelStyle: const TextStyle(color: Colors.white70, fontSize: 14),
  border: const OutlineInputBorder(
    borderSide: BorderSide(color: Colors.white24),
  ),
  enabledBorder: const OutlineInputBorder(
    borderSide: BorderSide(color: Colors.white24),
  ),
  focusedBorder: const OutlineInputBorder(
    borderSide: BorderSide(color: Colors.cyanAccent),
  ),
  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
);

ButtonStyle _outlinedButtonStyle() => OutlinedButton.styleFrom(
  foregroundColor: Colors.cyanAccent,
  side: const BorderSide(color: Colors.cyanAccent),
  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
);

class _TokenDraft {
  const _TokenDraft(this.label, this.scopes);

  final String label;
  final Set<McpScope> scopes;
}

class _CreateTokenDialog extends StatefulWidget {
  const _CreateTokenDialog();

  @override
  State<_CreateTokenDialog> createState() => _CreateTokenDialogState();
}

class _CreateTokenDialogState extends State<_CreateTokenDialog> {
  final TextEditingController _labelController = TextEditingController();
  final Set<McpScope> _scopes = {McpScope.readOnly};

  @override
  void dispose() {
    _labelController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: const Color(0xFF1E1E1E),
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Colors.cyanAccent, width: 1.5),
      ),
      title: const Text(
        'Create MCP Token',
        style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
      ),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const ValueKey('mcp-token-label-field'),
              controller: _labelController,
              decoration: _fieldDecoration(
                'Label (for example the client name)',
              ),
              style: const TextStyle(color: Colors.white, fontSize: 14),
            ),
            const SizedBox(height: 12),
            for (final scope in McpScope.values)
              Row(
                children: [
                  Checkbox(
                    value: _scopes.contains(scope),
                    activeColor: Colors.cyanAccent,
                    checkColor: const Color(0xFF1E1E1E),
                    onChanged: (selected) {
                      setState(() {
                        if (selected ?? false) {
                          _scopes.add(scope);
                        } else {
                          _scopes.remove(scope);
                        }
                      });
                    },
                  ),
                  Expanded(
                    child: Text(
                      _scopeLabel(scope),
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
      actions: [
        OutlinedButton(
          style: _outlinedButtonStyle(),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text(
            'CANCEL',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
          ),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.cyan[800],
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
          onPressed: () {
            if (_scopes.isEmpty) return;
            Navigator.of(
              context,
            ).pop(_TokenDraft(_labelController.text.trim(), {..._scopes}));
          },
          child: const Text(
            'CREATE',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
          ),
        ),
      ],
    );
  }

  String _scopeLabel(McpScope scope) => switch (scope) {
    McpScope.readOnly => 'Read-only: device status, info and configuration',
    McpScope.deviceControl => 'Device control: change channel and timebase',
    McpScope.acquisition =>
      'Acquisition: capture, cancel and read waveform data',
    McpScope.analysis => 'Analysis: measurements and spectrum',
  };
}
