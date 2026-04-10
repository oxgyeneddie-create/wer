import 'dart:ui';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'home_screen.dart';
import 'signup_screen.dart';
import 'supabase_service.dart';
import 'theme.dart';

// ─── Saved Account Model ───────────────────────────────────────────────────
class SavedAccount {
  final String uid;
  final String email;
  final String displayName;
  final String? avatarUrl;
  final bool isArtist;

  SavedAccount({
    required this.uid,
    required this.email,
    required this.displayName,
    this.avatarUrl,
    required this.isArtist,
  });

  Map<String, dynamic> toJson() => {
        'uid': uid,
        'email': email,
        'displayName': displayName,
        'avatarUrl': avatarUrl,
        'isArtist': isArtist,
      };

  factory SavedAccount.fromJson(Map<String, dynamic> j) => SavedAccount(
        uid: j['uid'],
        email: j['email'],
        displayName: j['displayName'],
        avatarUrl: j['avatarUrl'],
        isArtist: j['isArtist'] ?? false,
      );
}

class AccountStorage {
  static const _key = 'wer_saved_accounts';

  static Future<List<SavedAccount>> loadAll() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return [];
    final List decoded = jsonDecode(raw);
    return decoded.map((e) => SavedAccount.fromJson(e)).toList();
  }

  static Future<void> upsert(SavedAccount account) async {
    final prefs = await SharedPreferences.getInstance();
    final list = await loadAll();
    list.removeWhere((a) => a.uid == account.uid);
    list.insert(0, account);
    await prefs.setString(
        _key, jsonEncode(list.map((a) => a.toJson()).toList()));
  }

  static Future<void> remove(String uid) async {
    final prefs = await SharedPreferences.getInstance();
    final list = await loadAll();
    list.removeWhere((a) => a.uid == uid);
    await prefs.setString(
        _key, jsonEncode(list.map((a) => a.toJson()).toList()));
  }
}

// ─── Login Screen ──────────────────────────────────────────────────────────
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen>
    with TickerProviderStateMixin {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _isPasswordVisible = false;
  bool _isLoading = false;
  bool _rememberMe = false;

  List<SavedAccount> _savedAccounts = [];
  bool _showAccountPicker = false;
  String? _switchingUid;

  // dropdown selected value
  String? _selectedEmail;

  late AnimationController _fadeCtrl;
  late Animation<double> _fadeAnim;

  @override
  void initState() {
    super.initState();
    _fadeCtrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 500));
    _fadeAnim = CurvedAnimation(parent: _fadeCtrl, curve: Curves.easeOut);
    _initAccounts();
  }

  @override
  void dispose() {
    _fadeCtrl.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _initAccounts() async {
    final accounts = await AccountStorage.loadAll();
    if (!mounted) return;
    setState(() {
      _savedAccounts = accounts;
      _showAccountPicker = accounts.isNotEmpty;
    });
    _fadeCtrl.forward();
    if (accounts.isEmpty) _checkAutoLogin();
  }

  Future<void> _checkAutoLogin() async {
    final prefs = await SharedPreferences.getInstance();
    final savedEmail = prefs.getString('email');
    final savedPassword = prefs.getString('password');
    final remember = prefs.getBool('rememberMe') ?? false;
    if (remember && savedEmail != null && savedPassword != null) {
      setState(() => _isLoading = true);
      try {
        await FirebaseAuth.instance.signInWithEmailAndPassword(
          email: savedEmail,
          password: savedPassword,
        );
        if (mounted) {
          Navigator.pushReplacement(
              context, MaterialPageRoute(builder: (_) => HomeScreen()));
        }
      } catch (_) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _login() async {
    setState(() => _isLoading = true);
    try {
      final cred = await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: _emailController.text.trim(),
        password: _passwordController.text.trim(),
      );
      if (_rememberMe) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('email', _emailController.text.trim());
        await prefs.setString('password', _passwordController.text.trim());
        await prefs.setBool('rememberMe', true);
      }
      await AccountStorage.upsert(SavedAccount(
        uid: cred.user!.uid,
        email: cred.user!.email ?? '',
        displayName:
            cred.user!.displayName ?? cred.user!.email?.split('@')[0] ?? 'User',
        avatarUrl: cred.user!.photoURL,
        isArtist: false,
      ));
      if (mounted) {
        Navigator.pushReplacement(
            context, MaterialPageRoute(builder: (_) => HomeScreen()));
      }
    } catch (e) {
      setState(() => _isLoading = false);
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Login failed: ${e.toString()}')));
    }
  }

  Future<void> _autoSignup() async {
    setState(() => _isLoading = true);
    try {
      final stamp = DateTime.now().millisecondsSinceEpoch;
      final email = 'wer_$stamp@autouser.wer';
      final password = 'WerAuto#$stamp';
      final displayName =
          'User ${stamp.toString().substring(stamp.toString().length - 4)}';
      final cred = await FirebaseAuth.instance.createUserWithEmailAndPassword(
          email: email, password: password);
      await cred.user?.updateDisplayName(displayName);
      await UserService.upsertUser(
          uid: cred.user!.uid,
          email: email,
          displayName: displayName,
          photoUrl: cred.user?.photoURL);
      await UserService.updateUser(
          {'is_artist': false, 'roots': 0, 'followers': 0, 'following': 0});
      await AccountStorage.upsert(SavedAccount(
          uid: cred.user!.uid,
          email: email,
          displayName: displayName,
          isArtist: false));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Account created automatically. Welcome to WER!')));
        Navigator.pushReplacement(
            context, MaterialPageRoute(builder: (_) => HomeScreen()));
      }
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Auto signup failed: ${e.toString()}')));
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _switchToAccount(SavedAccount account) async {
    setState(() => _switchingUid = account.uid);
    HapticFeedback.mediumImpact();
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedPw = prefs.getString('pw_${account.uid}');
      if (savedPw == null) {
        _showPasswordPrompt(account);
        setState(() => _switchingUid = null);
        return;
      }
      await FirebaseAuth.instance.signOut();
      await FirebaseAuth.instance.signInWithEmailAndPassword(
          email: account.email, password: savedPw);
      await AccountStorage.upsert(account);
      if (mounted) {
        Navigator.pushReplacement(
            context, MaterialPageRoute(builder: (_) => HomeScreen()));
      }
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Switch failed: ${e.toString()}')));
      setState(() => _switchingUid = null);
    }
  }

  void _showPasswordPrompt(SavedAccount account) {
    final pwCtrl = TextEditingController();
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => _PasswordPromptSheet(
        account: account,
        controller: pwCtrl,
        onConfirm: (pw) async {
          Navigator.pop(context);
          setState(() => _switchingUid = account.uid);
          try {
            await FirebaseAuth.instance.signOut();
            await FirebaseAuth.instance.signInWithEmailAndPassword(
                email: account.email, password: pw);
            final prefs = await SharedPreferences.getInstance();
            await prefs.setString('pw_${account.uid}', pw);
            await AccountStorage.upsert(account);
            if (mounted) {
              Navigator.pushReplacement(
                  context, MaterialPageRoute(builder: (_) => HomeScreen()));
            }
          } catch (e) {
            if (mounted)
              ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Wrong password: ${e.toString()}')));
            setState(() => _switchingUid = null);
          }
        },
      ),
    );
  }

  Future<void> _googleSignIn() async {
    setState(() => _isLoading = true);
    try {
      final googleUser = await GoogleSignIn().signIn();
      if (googleUser == null) {
        setState(() => _isLoading = false);
        return;
      }
      final googleAuth = await googleUser.authentication;
      final credential = GoogleAuthProvider.credential(
          accessToken: googleAuth.accessToken, idToken: googleAuth.idToken);
      final cred =
          await FirebaseAuth.instance.signInWithCredential(credential);
      await UserService.upsertUser(
          uid: cred.user!.uid,
          email: cred.user!.email ?? '',
          displayName: cred.user!.displayName ?? 'User',
          photoUrl: cred.user!.photoURL);
      await AccountStorage.upsert(SavedAccount(
          uid: cred.user!.uid,
          email: cred.user!.email ?? '',
          displayName: cred.user!.displayName ?? 'User',
          avatarUrl: cred.user!.photoURL,
          isArtist: false));
      if (mounted) {
        Navigator.pushReplacement(
            context, MaterialPageRoute(builder: (_) => HomeScreen()));
      }
    } catch (e) {
      setState(() => _isLoading = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Google sign-in failed: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF1A0A00),
      body: Stack(
        children: [
          const Positioned.fill(child: _AmbientBackground()),
          SafeArea(
            child: FadeTransition(
              opacity: _fadeAnim,
              child: _showAccountPicker && _savedAccounts.isNotEmpty
                  ? _buildAccountPicker()
                  : _buildLoginForm(),
            ),
          ),
        ],
      ),
    );
  }

  // ─── Account Picker (unchanged) ──────────────────────────────────────────
  Widget _buildAccountPicker() {
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      child: Column(
        children: [
          const SizedBox(height: 20),
          ShaderMask(
            shaderCallback: (b) => const LinearGradient(
                    colors: [Color(0xFFFFD166), Color(0xFFD4A017)])
                .createShader(b),
            child: const Text('WER',
                style: TextStyle(
                    fontSize: 36,
                    fontWeight: FontWeight.w900,
                    color: Colors.white,
                    letterSpacing: 8)),
          ),
          const SizedBox(height: 6),
          const Text("Who's listening?",
              style: TextStyle(color: Color(0xFFB08040), fontSize: 15)),
          const SizedBox(height: 32),
          ..._savedAccounts.map((a) => _AccountPickerCard(
                account: a,
                isSwitching: _switchingUid == a.uid,
                onTap: () => _switchToAccount(a),
              )),
          const SizedBox(height: 12),
          _glassButton(
            onTap: () => Navigator.push(context,
                    MaterialPageRoute(builder: (_) => const SignupScreen()))
                .then((_) => _initAccounts()),
            child: const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.add_circle_outline,
                    color: Color(0xFFD4A017), size: 18),
                SizedBox(width: 8),
                Text('Add Account',
                    style: TextStyle(
                        color: Color(0xFFD4A017),
                        fontWeight: FontWeight.w700,
                        fontSize: 15)),
              ],
            ),
          ),
          const SizedBox(height: 12),
          TextButton(
            onPressed: () => setState(() => _showAccountPicker = false),
            child: const Text('Use a different account',
                style: TextStyle(color: Color(0xFF8B6020), fontSize: 13)),
          ),
          const SizedBox(height: 24),
          _SocialSignInRow(onGoogle: _googleSignIn),
        ],
      ),
    );
  }

  // ─── Login Form — with email dropdown ────────────────────────────────────
  Widget _buildLoginForm() {
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      child: Column(
        children: [
          const SizedBox(height: 32),

          // Logo
          ShaderMask(
            shaderCallback: (b) => const LinearGradient(
                    colors: [Color(0xFFFFD166), Color(0xFFD4A017)])
                .createShader(b),
            child: const Text('WER',
                style: TextStyle(
                    fontSize: 36,
                    fontWeight: FontWeight.w900,
                    color: Colors.white,
                    letterSpacing: 8)),
          ),
          const SizedBox(height: 4),
          const Text('East African Music Platform',
              style: TextStyle(color: Color(0xFFB08040), fontSize: 13)),
          const SizedBox(height: 36),

          _GlassCard(
            child: Column(children: [

              // ── Email dropdown (only if saved accounts exist) ──────────
              if (_savedAccounts.isNotEmpty) ...[
                _SavedEmailDropdown(
                  accounts: _savedAccounts,
                  selectedEmail: _selectedEmail,
                  onSelect: (email) {
                    setState(() => _selectedEmail = email);
                    _emailController.text = email;
                    // auto-focus password field
                    FocusScope.of(context).nextFocus();
                  },
                ),
                const SizedBox(height: 10),
                Row(children: [
                  const Expanded(child: Divider(color: Color(0xFF3D2000))),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 10),
                    child: Text('or type manually',
                        style: TextStyle(
                            color: Color(0xFF8B6020), fontSize: 11)),
                  ),
                  const Expanded(child: Divider(color: Color(0xFF3D2000))),
                ]),
                const SizedBox(height: 10),
              ],

              // ── Email field ─────────────────────────────────────────────
              _glassField(
                controller: _emailController,
                hint: 'Email',
                icon: Icons.email_outlined,
              ),
              const SizedBox(height: 14),

              // ── Password field ──────────────────────────────────────────
              _glassField(
                controller: _passwordController,
                hint: 'Password',
                icon: Icons.lock_outline,
                obscure: !_isPasswordVisible,
                suffix: IconButton(
                  icon: Icon(
                    _isPasswordVisible
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                    color: const Color(0xFF8B6020),
                    size: 20,
                  ),
                  onPressed: () =>
                      setState(() => _isPasswordVisible = !_isPasswordVisible),
                ),
              ),
              const SizedBox(height: 10),

              // ── Remember me ─────────────────────────────────────────────
              Row(children: [
                SizedBox(
                  width: 24,
                  height: 24,
                  child: Checkbox(
                    value: _rememberMe,
                    onChanged: (v) => setState(() => _rememberMe = v ?? false),
                    activeColor: const Color(0xFFD4A017),
                    checkColor: Colors.black,
                    side: const BorderSide(color: Color(0xFF8B6020)),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(4)),
                  ),
                ),
                const SizedBox(width: 8),
                const Text('Remember Me',
                    style: TextStyle(
                        color: Color(0xFF8B6020), fontSize: 13)),
              ]),
            ]),
          ),

          const SizedBox(height: 20),

          // ── Login button ─────────────────────────────────────────────────
          _goldButton(
            onTap: _isLoading ? null : _login,
            label: 'Login',
            isLoading: _isLoading,
          ),
          const SizedBox(height: 10),

          // ── Instant account ──────────────────────────────────────────────
          _glassButton(
            onTap: _isLoading ? null : _autoSignup,
            child: const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.bolt_outlined,
                    color: Color(0xFFD4A017), size: 18),
                SizedBox(width: 8),
                Text('Instant Account (No Typing)',
                    style: TextStyle(
                        color: Color(0xFFD4A017),
                        fontWeight: FontWeight.w700,
                        fontSize: 14)),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // ── Back to saved accounts ───────────────────────────────────────
          if (_savedAccounts.isNotEmpty)
            TextButton(
              onPressed: () => setState(() => _showAccountPicker = true),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.people_outline,
                      color: Color(0xFF8B6020), size: 15),
                  SizedBox(width: 6),
                  Text('Saved accounts',
                      style: TextStyle(
                          color: Color(0xFF8B6020), fontSize: 13)),
                ],
              ),
            ),

          TextButton(
            onPressed: () => Navigator.push(context,
                MaterialPageRoute(builder: (_) => const SignupScreen())),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.person_add_outlined,
                    color: Color(0xFFD4A017), size: 15),
                SizedBox(width: 6),
                Text("Don't have an account? Sign Up",
                    style: TextStyle(color: Color(0xFFD4A017))),
              ],
            ),
          ),

          const SizedBox(height: 12),
          _SocialSignInRow(onGoogle: _googleSignIn),
          const SizedBox(height: 32),
        ],
      ),
    );
  }

  Widget _glassField({
    required TextEditingController controller,
    required String hint,
    required IconData icon,
    bool obscure = false,
    Widget? suffix,
  }) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: TextField(
          controller: controller,
          obscureText: obscure,
          style: const TextStyle(color: Colors.white, fontSize: 14),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: const TextStyle(color: Color(0xFF8B6020)),
            prefixIcon:
                Icon(icon, color: const Color(0xFFD4A017), size: 20),
            suffixIcon: suffix,
            filled: true,
            fillColor: Colors.white.withOpacity(0.07),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide:
                  BorderSide(color: Colors.white.withOpacity(0.12)),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide:
                  BorderSide(color: Colors.white.withOpacity(0.12)),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: const BorderSide(
                  color: Color(0xFFD4A017), width: 1.5),
            ),
            contentPadding: const EdgeInsets.symmetric(
                horizontal: 16, vertical: 14),
          ),
        ),
      ),
    );
  }

  Widget _goldButton(
      {VoidCallback? onTap,
      required String label,
      bool isLoading = false}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: double.infinity,
        height: 52,
        decoration: BoxDecoration(
          gradient: const LinearGradient(
              colors: [Color(0xFFFFD166), Color(0xFFD4A017)]),
          borderRadius: BorderRadius.circular(30),
          boxShadow: [
            BoxShadow(
                color: const Color(0xFFD4A017).withOpacity(0.4),
                blurRadius: 20,
                offset: const Offset(0, 8))
          ],
        ),
        child: Center(
          child: isLoading
              ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                      color: Colors.black, strokeWidth: 2.5))
              : Text(label,
                  style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: Colors.black,
                      letterSpacing: 0.5)),
        ),
      ),
    );
  }

  Widget _glassButton({VoidCallback? onTap, required Widget child}) {
    return GestureDetector(
      onTap: onTap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(30),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
          child: Container(
            width: double.infinity,
            height: 50,
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.07),
              borderRadius: BorderRadius.circular(30),
              border: Border.all(
                  color: const Color(0xFFD4A017).withOpacity(0.4)),
            ),
            child: Center(child: child),
          ),
        ),
      ),
    );
  }
}

// ─── Saved Email Dropdown ─────────────────────────────────────────────────
// Shows inside the login form — tap an account to prefill email field
class _SavedEmailDropdown extends StatelessWidget {
  final List<SavedAccount> accounts;
  final String? selectedEmail;
  final ValueChanged<String> onSelect;

  const _SavedEmailDropdown({
    required this.accounts,
    required this.selectedEmail,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: Container(
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.07),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
                color: selectedEmail != null
                    ? const Color(0xFFD4A017).withOpacity(0.5)
                    : Colors.white.withOpacity(0.12)),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              isExpanded: true,
              dropdownColor: const Color(0xFF1A0A00),
              value: selectedEmail,
              icon: const Icon(Icons.keyboard_arrow_down,
                  color: Color(0xFFD4A017), size: 20),
              hint: const Row(children: [
                Icon(Icons.people_outline,
                    color: Color(0xFFD4A017), size: 18),
                SizedBox(width: 10),
                Text('Choose saved account',
                    style: TextStyle(
                        color: Color(0xFF8B6020), fontSize: 14)),
              ]),
              items: accounts.map((a) {
                return DropdownMenuItem<String>(
                  value: a.email,
                  child: Row(children: [
                    // Avatar
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: const LinearGradient(colors: [
                          Color(0xFFFFD166),
                          Color(0xFF7B2FBE)
                        ]),
                        border: Border.all(
                            color: const Color(0xFFD4A017).withOpacity(0.4),
                            width: 1.2),
                      ),
                      child: a.avatarUrl != null
                          ? ClipOval(
                              child: Image.network(a.avatarUrl!,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) =>
                                      _initials(a.displayName)))
                          : _initials(a.displayName),
                    ),
                    const SizedBox(width: 10),
                    // Name + email
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(a.displayName,
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis),
                          Text(a.email,
                              style: const TextStyle(
                                  color: Color(0xFF8B6020), fontSize: 11),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis),
                        ],
                      ),
                    ),
                    // Artist badge
                    if (a.isArtist)
                      const Text('🎤', style: TextStyle(fontSize: 13)),
                  ]),
                );
              }).toList(),
              onChanged: (val) {
                if (val != null) onSelect(val);
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _initials(String name) => Center(
        child: Text(
          name.isNotEmpty ? name[0].toUpperCase() : 'W',
          style: const TextStyle(
              color: Colors.black,
              fontWeight: FontWeight.w800,
              fontSize: 14),
        ),
      );
}

// ─── Account Picker Card (unchanged) ──────────────────────────────────────
class _AccountPickerCard extends StatelessWidget {
  final SavedAccount account;
  final bool isSwitching;
  final VoidCallback onTap;

  const _AccountPickerCard({
    required this.account,
    required this.isSwitching,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: GestureDetector(
        onTap: isSwitching ? null : onTap,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              padding:
                  const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
              decoration: BoxDecoration(
                color: Colors.white
                    .withOpacity(isSwitching ? 0.12 : 0.07),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                    color: const Color(0xFFD4A017)
                        .withOpacity(isSwitching ? 0.6 : 0.25)),
                boxShadow: [
                  BoxShadow(
                      color: const Color(0xFFD4A017)
                          .withOpacity(isSwitching ? 0.15 : 0.0),
                      blurRadius: 20)
                ],
              ),
              child: Row(children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const LinearGradient(colors: [
                      Color(0xFFFFD166),
                      Color(0xFF7B2FBE)
                    ]),
                    border: Border.all(
                        color: const Color(0xFFD4A017).withOpacity(0.5),
                        width: 1.5),
                  ),
                  child: account.avatarUrl != null
                      ? ClipOval(
                          child: Image.network(account.avatarUrl!,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) =>
                                  _initials(account.displayName)))
                      : _initials(account.displayName),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(account.displayName,
                            style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                fontSize: 15)),
                        const SizedBox(height: 2),
                        Text(account.email,
                            style: const TextStyle(
                                color: Color(0xFF8B6020), fontSize: 12),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis),
                        if (account.isArtist)
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: const Color(0xFFD4A017)
                                    .withOpacity(0.15),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                    color: const Color(0xFFD4A017)
                                        .withOpacity(0.4)),
                              ),
                              child: const Text('🎤 Artist',
                                  style: TextStyle(
                                      color: Color(0xFFD4A017),
                                      fontSize: 10,
                                      fontWeight: FontWeight.w600)),
                            ),
                          ),
                      ]),
                ),
                isSwitching
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                            color: Color(0xFFD4A017), strokeWidth: 2))
                    : const Icon(Icons.chevron_right_rounded,
                        color: Color(0xFFD4A017), size: 22),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _initials(String name) => Center(
        child: Text(
          name.isNotEmpty ? name[0].toUpperCase() : 'W',
          style: const TextStyle(
              color: Colors.black,
              fontWeight: FontWeight.w800,
              fontSize: 18),
        ),
      );
}

// ─── Password Prompt Bottom Sheet (unchanged) ─────────────────────────────
class _PasswordPromptSheet extends StatefulWidget {
  final SavedAccount account;
  final TextEditingController controller;
  final void Function(String) onConfirm;

  const _PasswordPromptSheet({
    required this.account,
    required this.controller,
    required this.onConfirm,
  });

  @override
  State<_PasswordPromptSheet> createState() => _PasswordPromptSheetState();
}

class _PasswordPromptSheetState extends State<_PasswordPromptSheet> {
  bool _obscure = true;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding:
          EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
          child: Container(
            padding: const EdgeInsets.fromLTRB(24, 20, 24, 36),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.08),
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(28)),
              border:
                  Border.all(color: Colors.white.withOpacity(0.12)),
            ),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                      color: Colors.white24,
                      borderRadius: BorderRadius.circular(2))),
              const SizedBox(height: 20),
              Text('Enter password for',
                  style: TextStyle(
                      color: Colors.white.withOpacity(0.6), fontSize: 13)),
              const SizedBox(height: 4),
              Text(widget.account.displayName,
                  style: const TextStyle(
                      color: Color(0xFFD4A017),
                      fontWeight: FontWeight.w700,
                      fontSize: 16)),
              const SizedBox(height: 20),
              TextField(
                controller: widget.controller,
                obscureText: _obscure,
                autofocus: true,
                style: const TextStyle(color: Colors.white),
                decoration: InputDecoration(
                  hintText: 'Password',
                  hintStyle:
                      const TextStyle(color: Color(0xFF8B6020)),
                  filled: true,
                  fillColor: Colors.white.withOpacity(0.07),
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none),
                  suffixIcon: IconButton(
                    icon: Icon(
                        _obscure
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                        color: const Color(0xFF8B6020),
                        size: 20),
                    onPressed: () =>
                        setState(() => _obscure = !_obscure),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              GestureDetector(
                onTap: () =>
                    widget.onConfirm(widget.controller.text.trim()),
                child: Container(
                  width: double.infinity,
                  height: 50,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                        colors: [Color(0xFFFFD166), Color(0xFFD4A017)]),
                    borderRadius: BorderRadius.circular(30),
                  ),
                  child: const Center(
                      child: Text('Switch Account',
                          style: TextStyle(
                              color: Colors.black,
                              fontWeight: FontWeight.w800,
                              fontSize: 15))),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

// ─── Social Sign-In Row (unchanged) ───────────────────────────────────────
class _SocialSignInRow extends StatelessWidget {
  final VoidCallback onGoogle;
  const _SocialSignInRow({required this.onGoogle});

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Row(children: [
        const Expanded(
            child: Divider(color: Color(0xFF3D2000), thickness: 1)),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 12),
          child: Text('or continue with',
              style: TextStyle(color: Color(0xFF8B6020), fontSize: 12)),
        ),
        const Expanded(
            child: Divider(color: Color(0xFF3D2000), thickness: 1)),
      ]),
      const SizedBox(height: 14),
      Row(children: [
        Expanded(
          child: GestureDetector(
            onTap: onGoogle,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                child: Container(
                  height: 50,
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.07),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                        color: Colors.white.withOpacity(0.12)),
                  ),
                  child: const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text('G',
                          style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              color: Colors.white)),
                      SizedBox(width: 8),
                      Text('Google',
                          style: TextStyle(
                              color: Colors.white70,
                              fontSize: 13,
                              fontWeight: FontWeight.w600)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: GestureDetector(
            onTap: () {
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                  content: Text('Apple Sign-In coming soon')));
            },
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                child: Container(
                  height: 50,
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.07),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                        color: Colors.white.withOpacity(0.12)),
                  ),
                  child: const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.apple, color: Colors.white, size: 22),
                      SizedBox(width: 8),
                      Text('Apple',
                          style: TextStyle(
                              color: Colors.white70,
                              fontSize: 13,
                              fontWeight: FontWeight.w600)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ]),
    ]);
  }
}

// ─── Glass Card (unchanged) ───────────────────────────────────────────────
class _GlassCard extends StatelessWidget {
  final Widget child;
  const _GlassCard({required this.child});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.07),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: Colors.white.withOpacity(0.12)),
          ),
          child: child,
        ),
      ),
    );
  }
}

// ─── Ambient Background (unchanged) ──────────────────────────────────────
class _AmbientBackground extends StatelessWidget {
  const _AmbientBackground();

  @override
  Widget build(BuildContext context) {
    return Stack(children: [
      Positioned(
        top: -60,
        left: -40,
        child: Container(
          width: 280,
          height: 280,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              colors: [
                const Color(0xFFD4A017).withOpacity(0.18),
                Colors.transparent
              ],
            ),
          ),
        ),
      ),
      Positioned(
        bottom: -80,
        right: -60,
        child: Container(
          width: 320,
          height: 320,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              colors: [
                const Color(0xFF7B2FBE).withOpacity(0.12),
                Colors.transparent
              ],
            ),
          ),
        ),
      ),
    ]);
  }
}