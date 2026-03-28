import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'home_screen.dart';
import 'supabase_service.dart';
import 'login_screen.dart'; // re-uses SavedAccount + AccountStorage

class SignupScreen extends StatefulWidget {
  const SignupScreen({super.key});

  @override
  State<SignupScreen> createState() => _SignupScreenState();
}

class _SignupScreenState extends State<SignupScreen>
    with SingleTickerProviderStateMixin {
  // ── existing controllers & state (ALL preserved) ──
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _isArtist = false;
  bool _isPasswordVisible = false;
  bool _isLoading = false;

  late AnimationController _fadeCtrl;
  late Animation<double> _fadeAnim;

  @override
  void initState() {
    super.initState();
    _fadeCtrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 500));
    _fadeAnim =
        CurvedAnimation(parent: _fadeCtrl, curve: Curves.easeOut);
    _fadeCtrl.forward();
  }

  @override
  void dispose() {
    _fadeCtrl.dispose();
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  // ── original signup logic (unchanged) ──
  Future<void> _signup() async {
    setState(() => _isLoading = true);
    try {
      final cred = await FirebaseAuth.instance
          .createUserWithEmailAndPassword(
        email: _emailController.text.trim(),
        password: _passwordController.text.trim(),
      );
      await UserService.upsertUser(
        uid: cred.user!.uid,
        email: _emailController.text.trim(),
        displayName: _nameController.text.trim(),
        photoUrl: cred.user?.photoURL,
      );
      await UserService.updateUser({
        'is_artist': _isArtist,
        'roots': 0,
        'followers': 0,
        'following': 0,
      });
      // save to account switcher
      await AccountStorage.upsert(SavedAccount(
        uid: cred.user!.uid,
        email: _emailController.text.trim(),
        displayName: _nameController.text.trim(),
        isArtist: _isArtist,
      ));
      if (mounted) {
        Navigator.pushReplacement(
            context, MaterialPageRoute(builder: (_) => HomeScreen()));
      }
    } catch (e) {
      setState(() => _isLoading = false);
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Signup failed: ${e.toString()}')));
    }
  }

  // ── new: Google sign-in ──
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
          accessToken: googleAuth.accessToken,
          idToken: googleAuth.idToken);
      final cred =
          await FirebaseAuth.instance.signInWithCredential(credential);
      await UserService.upsertUser(
        uid: cred.user!.uid,
        email: cred.user!.email ?? '',
        displayName: cred.user!.displayName ?? 'User',
        photoUrl: cred.user!.photoURL,
      );
      await AccountStorage.upsert(SavedAccount(
        uid: cred.user!.uid,
        email: cred.user!.email ?? '',
        displayName: cred.user!.displayName ?? 'User',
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
          SnackBar(content: Text('Google sign-in failed: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF1A0A00),
      body: Stack(children: [
        const Positioned.fill(child: _SignupAmbientBackground()),
        SafeArea(
          child: FadeTransition(
            opacity: _fadeAnim,
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              padding:
                  const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
              child: Column(children: [
                const SizedBox(height: 24),

                // ── logo ──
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
                const Text('Create your account',
                    style: TextStyle(
                        color: Color(0xFFB08040), fontSize: 13)),
                const SizedBox(height: 32),

                // ── glass form card ──
                _GlassFormCard(
                  child: Column(children: [
                    _glassField(
                      controller: _nameController,
                      hint: 'Full Name',
                      icon: Icons.person_outline,
                    ),
                    const SizedBox(height: 14),
                    _glassField(
                      controller: _emailController,
                      hint: 'Email',
                      icon: Icons.email_outlined,
                    ),
                    const SizedBox(height: 14),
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
                        onPressed: () => setState(
                            () => _isPasswordVisible = !_isPasswordVisible),
                      ),
                    ),
                    const SizedBox(height: 16),

                    // ── isArtist toggle (original logic preserved) ──
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: BackdropFilter(
                        filter:
                            ImageFilter.blur(sigmaX: 8, sigmaY: 8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 14),
                          decoration: BoxDecoration(
                            color: _isArtist
                                ? const Color(0xFFD4A017).withOpacity(0.1)
                                : Colors.white.withOpacity(0.05),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                                color: _isArtist
                                    ? const Color(0xFFD4A017)
                                        .withOpacity(0.4)
                                    : Colors.white.withOpacity(0.1)),
                          ),
                          child: Row(children: [
                            AnimatedContainer(
                              duration: const Duration(milliseconds: 200),
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: _isArtist
                                    ? const Color(0xFFD4A017)
                                        .withOpacity(0.2)
                                    : Colors.white.withOpacity(0.06),
                                border: Border.all(
                                    color: _isArtist
                                        ? const Color(0xFFD4A017)
                                        : Colors.white24),
                              ),
                              child: Center(
                                child: Text(
                                  _isArtist ? '🎤' : '🎧',
                                  style: const TextStyle(fontSize: 18),
                                ),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'I am an Artist',
                                      style: TextStyle(
                                          color: _isArtist
                                              ? const Color(0xFFD4A017)
                                              : Colors.white,
                                          fontWeight: FontWeight.w700,
                                          fontSize: 14),
                                    ),
                                    const SizedBox(height: 2),
                                    const Text(
                                      'Upload and sell your music',
                                      style: TextStyle(
                                          color: Color(0xFF8B6020),
                                          fontSize: 11),
                                    ),
                                  ]),
                            ),
                            Switch(
                              value: _isArtist,
                              onChanged: (v) {
                                HapticFeedback.lightImpact();
                                setState(() => _isArtist = v);
                              },
                              activeColor: const Color(0xFFD4A017),
                              inactiveThumbColor: const Color(0xFF5A3A10),
                              inactiveTrackColor:
                                  Colors.white.withOpacity(0.12),
                              trackOutlineColor:
                                  WidgetStateProperty.all(
                                      Colors.transparent),
                            ),
                          ]),
                        ),
                      ),
                    ),
                  ]),
                ),

                const SizedBox(height: 22),

                // ── create account button ──
                GestureDetector(
                  onTap: _isLoading ? null : _signup,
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
                      child: _isLoading
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(
                                  color: Colors.black, strokeWidth: 2.5))
                          : const Text('Create Account',
                              style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.black)),
                    ),
                  ),
                ),

                const SizedBox(height: 14),

                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Already have an account? Login',
                      style: TextStyle(color: Color(0xFFD4A017))),
                ),

                const SizedBox(height: 16),

                // ── social sign-in (shared widget) ──
                _SignupSocialRow(onGoogle: _googleSignIn),

                const SizedBox(height: 32),
              ]),
            ),
          ),
        ),
      ]),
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
}

// ─── Glass Form Card ──────────────────────────────────────────────────────
class _GlassFormCard extends StatelessWidget {
  final Widget child;
  const _GlassFormCard({required this.child});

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
            border:
                Border.all(color: Colors.white.withOpacity(0.12)),
          ),
          child: child,
        ),
      ),
    );
  }
}

// ─── Social Sign-In Row (signup variant) ─────────────────────────────────
class _SignupSocialRow extends StatelessWidget {
  final VoidCallback onGoogle;
  const _SignupSocialRow({required this.onGoogle});

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Row(children: [
        const Expanded(
            child: Divider(color: Color(0xFF3D2000), thickness: 1)),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 12),
          child: Text('or sign up with',
              style: TextStyle(
                  color: Color(0xFF8B6020), fontSize: 12)),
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

// ─── Ambient Background ───────────────────────────────────────────────────
class _SignupAmbientBackground extends StatelessWidget {
  const _SignupAmbientBackground();

  @override
  Widget build(BuildContext context) {
    return Stack(children: [
      Positioned(
        top: -80,
        right: -50,
        child: Container(
          width: 300,
          height: 300,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(colors: [
              const Color(0xFF7B2FBE).withOpacity(0.15),
              Colors.transparent
            ]),
          ),
        ),
      ),
      Positioned(
        bottom: -60,
        left: -40,
        child: Container(
          width: 260,
          height: 260,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(colors: [
              const Color(0xFFD4A017).withOpacity(0.12),
              Colors.transparent
            ]),
          ),
        ),
      ),
    ]);
  }
}