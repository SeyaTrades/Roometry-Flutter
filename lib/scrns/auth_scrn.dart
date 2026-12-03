import 'package:flutter/material.dart';
import '../core/app_cfg.dart';
import '../data/app_ctrl.dart';
import '../data/app_data.dart';
import '../data/cloud_repo.dart' show plainError;

// The first page: sign in or create an account. Once signed in, the planner opens.
class LoginScrn extends StatelessWidget {
  final AppCtrl ctrl;

  const LoginScrn({super.key, required this.ctrl});

  @override
  Widget build(BuildContext context) {
    final ui = UiCfg.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.all(ui.pad * 1.5),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                children: [
                  Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(color: PalCfg.accent, borderRadius: BorderRadius.circular(18)),
                    child: const Icon(Icons.weekend, size: 34, color: Colors.white),
                  ),
                  const SizedBox(height: 8),
                  const Text('Roometry', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700, color: PalCfg.ink)),
                  const SizedBox(height: 4),
                  const Text('Plan your room, try layouts, and check the cost in pesos.', textAlign: TextAlign.center, style: TextStyle(color: PalCfg.muted)),
                  const SizedBox(height: 18),
                  AuthForm(ctrl: ctrl),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class AuthForm extends StatefulWidget {
  final AppCtrl ctrl;

  const AuthForm({super.key, required this.ctrl});

  @override
  State<AuthForm> createState() => _AuthFormState();
}

class _AuthFormState extends State<AuthForm> {
  final _formKey = GlobalKey<FormState>();
  bool _isSignup = false;
  bool _busy = false;
  String? _error;
  String? _info;
  String _email = '';
  String _pass = '';
  String _name = '';

  Future<void> _submit() async {
    if (_busy || !(_formKey.currentState?.validate() ?? false)) return;
    _formKey.currentState?.save();
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });
    try {
      if (_isSignup) {
        final inNow = await widget.ctrl.doSignup(_email.trim(), _pass, _name.trim());
        if (!inNow && mounted) {
          setState(() {
            _isSignup = false;
            _info = 'Account created. Open the link we emailed you, then sign in here.';
          });
        }
      } else {
        await widget.ctrl.doLogin(_email.trim(), _pass);
      }
    } catch (e) {
      if (mounted) setState(() => _error = plainError(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(color: PalCfg.surface, borderRadius: BorderRadius.circular(14), border: Border.all(color: PalCfg.border)),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(_isSignup ? 'Create Account' : 'Sign In to Roometry', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: PalCfg.ink)),
            const SizedBox(height: 4),
            const Text('Your saved rooms belong to your account, on any device.', style: TextStyle(fontSize: 12, color: PalCfg.muted)),
            const SizedBox(height: 16),
            if (_isSignup) ...[
              TextFormField(
                key: const ValueKey('name'),
                decoration: const InputDecoration(labelText: 'Display Name', border: OutlineInputBorder()),
                validator: (v) => (v == null || v.trim().length < 2) ? 'Enter a name' : null,
                onSaved: (v) => _name = v ?? '',
              ),
              const SizedBox(height: 12),
            ],
            TextFormField(
              key: const ValueKey('email'),
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              decoration: const InputDecoration(labelText: 'Email', border: OutlineInputBorder()),
              validator: (v) => (v == null || !v.contains('@')) ? 'Enter a valid email' : null,
              onSaved: (v) => _email = v ?? '',
            ),
            const SizedBox(height: 12),
            TextFormField(
              key: const ValueKey('pass'),
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Password', border: OutlineInputBorder()),
              validator: (v) => (v == null || v.length < 6) ? 'Use at least 6 characters' : null,
              onSaved: (v) => _pass = v ?? '',
              onFieldSubmitted: (_) => _submit(),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!, style: const TextStyle(color: Color(0xFFB3261E), fontSize: 13)),
            ],
            if (_info != null) ...[
              const SizedBox(height: 10),
              Text(_info!, style: const TextStyle(color: PalCfg.accent, fontSize: 13)),
            ],
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _busy ? null : _submit,
              style: FilledButton.styleFrom(backgroundColor: PalCfg.accent),
              child: _busy
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : Text(_isSignup ? 'Create Account' : 'Sign In'),
            ),
            TextButton(
              onPressed: _busy
                  ? null
                  : () => setState(() {
                        _isSignup = !_isSignup;
                        _error = null;
                        _info = null;
                      }),
              child: Text(_isSignup ? 'Already have an account? Sign In' : 'Need an account? Register'),
            ),
          ],
        ),
      ),
    );
  }
}

class AuthScrn extends StatefulWidget { // the Account tab: who is signed in, and planner settings
  final AppCtrl ctrl;
  final VoidCallback onStudio;

  const AuthScrn({super.key, required this.ctrl, required this.onStudio});

  @override
  State<AuthScrn> createState() => _AuthScrnState();
}

class _AuthScrnState extends State<AuthScrn> {
  @override
  Widget build(BuildContext context) {
    final ui = UiCfg.of(context);
    return SafeArea(
      child: ListenableBuilder(
        listenable: widget.ctrl,
        builder: (context, _) {
          return Center(
            child: SingleChildScrollView(
              padding: EdgeInsets.all(ui.pad * 1.5),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: Column(
                  children: [
                    if (!widget.ctrl.isGuest) _buildCard(),
                    const SizedBox(height: 16),
                    _buildSet(),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildCard() {
    final user = widget.ctrl.curUser!;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(color: PalCfg.surface, borderRadius: BorderRadius.circular(14), border: Border.all(color: PalCfg.border)),
      child: Column(
        children: [
          CircleAvatar(
            radius: 28,
            backgroundColor: PalCfg.accent,
            child: Text(user.name.isEmpty ? '?' : user.name[0].toUpperCase(), style: const TextStyle(fontSize: 22, color: Colors.white)),
          ),
          const SizedBox(height: 10),
          Text(user.name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: PalCfg.ink)),
          Text(user.email, style: const TextStyle(color: PalCfg.muted)),
          const SizedBox(height: 10),
          Text('Saved Rooms: ${widget.ctrl.savedRooms.length}', style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 14),
          if (widget.ctrl.hasDraft) ...[
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: widget.onStudio,
                style: FilledButton.styleFrom(backgroundColor: PalCfg.accent),
                child: const Text('Return to Studio & Save Draft'),
              ),
            ),
            const SizedBox(height: 8),
          ],
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(onPressed: () => widget.ctrl.doLogout(), icon: const Icon(Icons.logout, size: 18), label: const Text('Sign Out')),
          ),
        ],
      ),
    );
  }

  Widget _buildSet() {
    final p = widget.ctrl.prefs;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: PalCfg.surface, borderRadius: BorderRadius.circular(14), border: Border.all(color: PalCfg.border)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Planner Preferences', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: PalCfg.ink)),
          const SizedBox(height: 10),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Units', style: TextStyle(fontSize: 14)),
            trailing: SegmentedButton<UnitKind>(
              segments: const [
                ButtonSegment(value: UnitKind.metric, label: Text('Metric', style: TextStyle(fontSize: 11))),
                ButtonSegment(value: UnitKind.imperial, label: Text('Imperial', style: TextStyle(fontSize: 11))),
              ],
              selected: {p.unit},
              onSelectionChanged: (v) => widget.ctrl.setPrefs(p.copyWith(unit: v.first)),
            ),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('Snap to Grid (${p.unit == UnitKind.metric ? "5 cm" : "2 in"})', style: const TextStyle(fontSize: 14)),
            value: p.snapOn,
            onChanged: (v) => widget.ctrl.setPrefs(p.copyWith(snapOn: v)),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Show Blueprint Grid', style: TextStyle(fontSize: 14)),
            value: p.showGrid,
            onChanged: (v) => widget.ctrl.setPrefs(p.copyWith(showGrid: v)),
          ),
          const SizedBox(height: 6),
          const Text('When Switching Room Type', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          InputDecorator(
            decoration: const InputDecoration(isDense: true, border: OutlineInputBorder()), // avoids DropdownButtonFormField value/initialValue SDK drift
            child: DropdownButtonHideUnderline(
              child: DropdownButton<SwitchRule>(
                isExpanded: true,
                isDense: true,
                value: p.switchRule,
                items: const [
                  DropdownMenuItem(value: SwitchRule.ask, child: Text('Ask me (Save / Keep / Load Latest)')),
                  DropdownMenuItem(value: SwitchRule.loadLast, child: Text('Auto-load my latest room for that type')),
                  DropdownMenuItem(value: SwitchRule.keepItems, child: Text('Keep current furniture across rooms')),
                  DropdownMenuItem(value: SwitchRule.blank, child: Text('Always start empty')),
                ],
                onChanged: (v) {
                  if (v != null) widget.ctrl.setPrefs(p.copyWith(switchRule: v));
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}