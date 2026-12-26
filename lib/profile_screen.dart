import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:image_picker/image_picker.dart';
import 'package:image_cropper/image_cropper.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;
import 'login_screen.dart';
import 'signup_screen.dart';
import 'wer_providers.dart';
import 'studio_screen.dart';
import 'library_service.dart';
import 'library_register_screen.dart';
import 'theme.dart';
import 'globals.dart' show audioHandler;
import 'supabase_service.dart';
import 'mute_service.dart';
import 'song_cleanup.dart';
import 'favorites_service.dart';
import 'favourites_screen.dart';
import 'notifications_screen.dart';
import 'roots_wallet_screen.dart';
import 'app_role.dart';
import 'edit_studio_screen.dart';
import 'artists_screen.dart';
import 'neon_button.dart';
import 'song_actions.dart' show catalogCount;
import 'followed_artists.dart';
import 'home_screen.dart' show HomeScreen, werHeader, werBody;

// ─────────────────────────────────────────────────────────────
// PROFILE SCREEN
// Everyone starts as a listener. Creating music is a separate,
// opt-in step: "Open a library". Cover photos belong to libraries
// (artists) only. Listeners just have a profile photo.
//
// Library owners: the cover photo runs up behind the status bar,
// the artist name sits on top of it, and the small corner photo is
// gone. Account options (edit profile, photo, QR, switch account)
// live in the "Account" section of the list below.
// ─────────────────────────────────────────────────────────────
const Color _sub = Color(0xFFA39E94);
const Color _ok = Color(0xFF3DDC84);
const Color _errRed = Color(0xFFFF0000);

/// Web address of the hosted privacy policy (needed for the App Store).
/// While this is empty the in-app text is shown instead.
const String kPrivacyPolicyUrl = 'https://wer-legal.jostarsociety.workers.dev/';

// Three faces of the same screen:
//  listener     = the normal Profile tab (listeners)
//  studioHeader = the top part of the Studio tab (artists): cover, photo,
//                 stats, Roots wallet, Following avatars, Analytics button
//  studioSettings = the green Settings card at the bottom of the Studio tab
//  analytics    = "Analytics" (artists): numbers only, no settings
enum ProfileMode { listener, studioHeader, studioSettings, settingsPage, analytics }

// Used by the Studio tab so it can show the artist profile at the top
class StudioProfileHeader extends StatelessWidget {
  const StudioProfileHeader({super.key});
  @override
  Widget build(BuildContext context) =>
      const ProfileScreen(mode: ProfileMode.studioHeader);
}

// Settings card, shown at the bottom of the Studio tab (after My Catalog)
class StudioSettingsCard extends StatelessWidget {
  const StudioSettingsCard({super.key});
  @override
  Widget build(BuildContext context) =>
      const ProfileScreen(mode: ProfileMode.studioSettings);
}

class ProfileScreen extends StatefulWidget {
  final ProfileMode mode;
  const ProfileScreen({super.key, this.mode = ProfileMode.listener});
  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  String _displayName = '';
  String _username = '';
  String _bio = '';
  String _email = '';
  String? _photoUrl;
  bool _isUploading = false;
  int _rootsBalance = 0, _followersCount = 0, _followingCount = 0;
  int _favCount = 0;
  List<SavedAccount> _savedAccounts = [];

  Future<List<Map<String, dynamic>>>? _followedFuture;
  Map<String, dynamic>? _library; // set once the user has opened a library
  bool _libLoaded = false;
  int _libSongs = 0;
  bool _bioOpen = false;
  int _libPlays = 0;
  List<Map<String, dynamic>> _libRows = [];

  @override
  void initState() {
    super.initState();
    _loadUserData();
    _loadSavedAccounts();
    _loadLibrary();
    songsChanged.addListener(_loadLibrary);
    catalogCount.addListener(_syncCatalogCount);
    FavoritesService.load().then((_) => _syncFav());
    FavoritesService.ids.addListener(_syncFav);
  }

  // The Studio catalog is the one source of truth for the song count
  void _syncCatalogCount() {
    final n = catalogCount.value;
    if (n != null && mounted && n != _libSongs) setState(() => _libSongs = n);
  }

  void _syncFav() {
    if (mounted) setState(() => _favCount = FavoritesService.ids.value.length);
  }

  @override
  void dispose() {
    songsChanged.removeListener(_loadLibrary);
    catalogCount.removeListener(_syncCatalogCount);
    FavoritesService.ids.removeListener(_syncFav);
    super.dispose();
  }

  // ── Data ─────────────────────────────────────────────────
  void _loadUserData() {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    SharedPreferences.getInstance().then((prefs) {
      if (!mounted) return;
      setState(() {
        _displayName = prefs.getString('wer_name_${user.uid}') ??
            user.displayName ??
            user.email?.split('@')[0] ??
            'User';
        _photoUrl = prefs.getString('wer_photo_${user.uid}') ?? user.photoURL;
        _username = prefs.getString('wer_username_${user.uid}') ?? '';
        _bio = prefs.getString('wer_bio_${user.uid}') ?? '';
        _email = user.email ?? '';
      });
    });
    UserService.getUser(user.uid).then((data) async {
      if (data == null || !mounted) return;
      final name = data['display_name'] as String?;
      final photo = data['photo_url'] as String?;
      final username = (data['username'] as String?) ?? '';
      final bio = (data['bio'] as String?) ?? '';
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      setState(() {
        if (name != null && name.isNotEmpty) _displayName = name;
        if (photo != null && photo.isNotEmpty) _photoUrl = photo;
        _username = username;
        _bio = bio;
        _rootsBalance = data['roots_balance'] ?? 0;
        _followersCount = data['followers_count'] ?? 0;
        _followingCount = data['following_count'] ?? 0;
      });
      if (name != null && name.isNotEmpty) {
        prefs.setString('wer_name_${user.uid}', name);
      }
      if (photo != null && photo.isNotEmpty) {
        prefs.setString('wer_photo_${user.uid}', photo);
      }
      if (username.isNotEmpty) {
        prefs.setString('wer_username_${user.uid}', username);
      }
      if (bio.isNotEmpty) prefs.setString('wer_bio_${user.uid}', bio);
    });
  }

  Future<void> _loadSavedAccounts() async {
    final all = await AccountStorage.loadAll();
    final currentUid = FirebaseAuth.instance.currentUser?.uid;
    if (!mounted) return;
    setState(() {
      _savedAccounts = all.where((a) => a.uid != currentUid).toList();
    });
  }

  Future<void> _loadLibrary() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    try {
      final lib = await LibraryService.getMyLibrary(user.uid);
      int songs = 0;
      int plays = 0;
      List<Map<String, dynamic>> rows = [];
      if (lib != null) {
        // Same list the Studio catalog shows (everything this user uploaded),
        // so the header count and "My Catalog" can never disagree
        rows = List<Map<String, dynamic>>.from(
            await SongService.streamMySongs().first);
        songs = rows.length;
        for (final r in rows) {
          plays += ((r['plays'] ?? 0) as num).toInt();
        }
      }
      isArtistNotifier.value = lib != null; // Studio tab for artists
      if (!mounted) return;
      setState(() {
        _library = lib;
        _libSongs = songs;
        _libPlays = plays;
        _libRows = rows;
        _libLoaded = true;
      });
    } catch (_) {
      if (mounted) setState(() => _libLoaded = true);
    }
  }

  Future<void> _openLibrary() async {
    HapticFeedback.mediumImpact();
    final created = await Navigator.push<bool>(context,
        MaterialPageRoute(builder: (_) => const LibraryRegisterScreen()));
    if (created == true) await _loadLibrary();
  }

  // ── Small helpers ────────────────────────────────────────
  void _toast(String msg, {Color color = Colors.white}) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg,
          style: TextStyle(color: color, fontWeight: FontWeight.w600)),
      backgroundColor: WerColors.charcoalRaised,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ));
  }

  void _push(Widget screen) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => screen));

  // ── Profile photo (everyone) ─────────────────────────────
  Future<void> _pickProfileImage() async {
    try {
      final picked = await ImagePicker().pickImage(source: ImageSource.gallery);
      if (picked == null || !mounted) return;
      final cropped = await ImageCropper().cropImage(
          sourcePath: picked.path,
          aspectRatio: const CropAspectRatio(ratioX: 1, ratioY: 1),
          uiSettings: [
            AndroidUiSettings(
                toolbarTitle: 'Crop Profile Photo',
                toolbarColor: Colors.black,
                toolbarWidgetColor: Colors.white,
                lockAspectRatio: true),
            IOSUiSettings(
                title: 'Crop Profile Photo',
                aspectRatioLockEnabled: true,
                resetAspectRatioEnabled: false)
          ]);
      if (cropped == null || !mounted) return;
      final preview = await showDialog<bool>(
          context: context,
          builder: (_) => _AvatarPreviewDialog(file: File(cropped.path)));
      if (preview != true || !mounted) return;
      final file = File(cropped.path);
      setState(() => _isUploading = true);
      final user = FirebaseAuth.instance.currentUser!;
      final url = await R2Service.upload(
          file: file,
          folder: 'profiles',
          fileName: '${user.uid}_profile.jpg',
          contentType: 'image/jpeg');
      if (url == null) throw Exception('Upload returned nothing.');
      await user.updatePhotoURL(url);
      await UserService.updatePhotoUrl(user.uid, url);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('wer_photo_${user.uid}', url);
      if (mounted) {
        setState(() {
          _photoUrl = url;
          _isUploading = false;
        });
        _toast('Profile photo updated', color: _ok);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isUploading = false);
        _toast('Upload failed: $e', color: _errRed);
      }
    }
  }

  // ── Account actions ──────────────────────────────────────
  Future<void> _logOut() async {
    final confirmed = await showDialog<bool>(
        context: context,
        builder: (_) => AlertDialog(
            backgroundColor: WerColors.charcoalRaised,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: Text('Logout',
                style: werHeader(fontSize: 16, color: WerColors.warmWhite)),
            content: Text('Are you sure?', style: werBody(color: Colors.white70)),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: Text('Cancel', style: werBody(color: _sub))),
              TextButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('Logout',
                      style: TextStyle(color: _errRed))),
            ]));
    if (confirmed != true) return;
    final user = FirebaseAuth.instance.currentUser;
    if (user != null) await UserService.setOnline(false);
    await FirebaseAuth.instance.signOut();
    if (mounted) {
      Navigator.pushAndRemoveUntil(context,
          MaterialPageRoute(builder: (_) => LoginScreen()), (r) => false);
    }
  }

  Future<void> _switchToAccount(SavedAccount account) async {
    HapticFeedback.mediumImpact();
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedPw = prefs.getString('pw_${account.uid}');
      if (savedPw == null) {
        _showPasswordPrompt(account);
        return;
      }
      _toast('Switching account...');
      await FirebaseAuth.instance.signOut();
      await FirebaseAuth.instance
          .signInWithEmailAndPassword(email: account.email, password: savedPw);
      await AccountStorage.upsert(account);
      if (mounted) {
        Navigator.pushAndRemoveUntil(context,
            MaterialPageRoute(builder: (_) => HomeScreen()), (r) => false);
      }
    } catch (e) {
      if (mounted) _toast('Switch failed: $e', color: _errRed);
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
              try {
                await FirebaseAuth.instance.signOut();
                await FirebaseAuth.instance.signInWithEmailAndPassword(
                    email: account.email, password: pw);
                final prefs = await SharedPreferences.getInstance();
                await prefs.setString('pw_${account.uid}', pw);
                await AccountStorage.upsert(account);
                if (mounted) {
                  Navigator.pushAndRemoveUntil(
                      context,
                      MaterialPageRoute(builder: (_) => HomeScreen()),
                      (r) => false);
                }
              } catch (e) {
                if (mounted) _toast('Wrong password: $e', color: _errRed);
              }
            }));
  }

  void _showQR() {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    showModalBottomSheet(
        context: context,
        backgroundColor: Colors.transparent,
        builder: (_) => _QRSheet(
            uid: user.uid,
            name: _displayName,
            username: _username.isNotEmpty ? _username : _displayName));
  }

  void _openEditProfile() {
    showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => _EditProfileSheet(
            displayName: _displayName,
            username: _username,
            bio: _bio,
            onSave: (name, username, bio) async {
              setState(() {
                _displayName = name;
                _username = username;
                _bio = bio;
              });
              final user = FirebaseAuth.instance.currentUser;
              if (user == null) return;
              await user.updateDisplayName(name);
              await UserService.updateProfile(
                  uid: user.uid,
                  displayName: name,
                  username: username,
                  bio: bio);
              final prefs = await SharedPreferences.getInstance();
              prefs.setString('wer_name_${user.uid}', name);
              prefs.setString('wer_username_${user.uid}', username);
              prefs.setString('wer_bio_${user.uid}', bio);
            }));
  }

  Future<void> _openPrivacy() async {
    if (kPrivacyPolicyUrl.isNotEmpty) {
      try {
        final ok = await launchUrl(Uri.parse(kPrivacyPolicyUrl),
            mode: LaunchMode.externalApplication);
        if (ok) return;
      } catch (_) {}
    }
    if (mounted) _push(const _PrivacyPolicyScreen());
  }

  Future<void> _openHelp() async {
    final uri = Uri(
        scheme: 'mailto',
        path: 'jostarsociety@gmail.com',
        queryParameters: {'subject': 'WER support'});
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok && mounted) {
        _toast('Email us at jostarsociety@gmail.com');
      }
    } catch (_) {
      if (mounted) _toast('Email us at jostarsociety@gmail.com');
    }
  }

  // Artists: pen icon opens the edit screen (cover, photo, bio)
  Future<void> _openEditStudio() async {
    final lib = _library;
    if (lib == null) return;
    HapticFeedback.lightImpact();
    final saved = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
            builder: (_) =>
                EditStudioScreen(library: lib, fallbackPhotoUrl: _photoUrl)));
    if (saved == true && mounted) {
      _loadUserData();
      await _loadLibrary();
      _toast('Profile updated', color: _ok);
    }
  }

  // Following: open the artists list, then refresh the row when back
  Future<void> _openArtists() async {
    HapticFeedback.lightImpact();
    await Navigator.push(
        context, MaterialPageRoute(builder: (_) => const ArtistsScreen()));
    if (mounted) setState(() => _followedFuture = null);
  }

  Future<void> _openArtistSongs(Map<String, dynamic> a) async {
    await openFollowedProfile(context, a);
    if (mounted) setState(() => _followedFuture = null);
  }

  // Long-press an avatar: Play, Open profile, Info, Mute, Unfollow
  Future<void> _artistMenu(Map<String, dynamic> a) async {
    HapticFeedback.mediumImpact();
    final changed = await showFollowedArtistMenu(context, a);
    if (changed && mounted) {
      setState(() => _followedFuture = null);
      _loadUserData();
    }
  }

  // Artists: Analytics shows numbers only (settings are in the Studio tab)
  void _openAnalytics() {
    HapticFeedback.lightImpact();
    _push(Scaffold(
      backgroundColor: WerColors.charcoal,
      appBar: AppBar(
        backgroundColor: WerColors.charcoal,
        elevation: 0,
        iconTheme: const IconThemeData(color: WerColors.warmWhite),
        title: Text('Analytics',
            style: werHeader(fontSize: 18, color: WerColors.warmWhite)),
      ),
      body: const ProfileScreen(mode: ProfileMode.analytics),
    ));
  }

  // Roots link: Top up, Send Roots, Transactions (and Withdraw for artists)
  void _openWallet() =>
      _push(RootsWalletScreen(isArtist: _library != null));

  void _openStudio() {
    _push(Scaffold(
      backgroundColor: WerColors.charcoal,
      appBar: AppBar(
        backgroundColor: WerColors.charcoal,
        elevation: 0,
        iconTheme: const IconThemeData(color: WerColors.warmWhite),
        title: Text('Studio',
            style: werHeader(fontSize: 18, color: WerColors.warmWhite)),
      ),
      body: const StudioScreen(),
    ));
  }

  // ═════════════════════════════════════════════════════════
  // ACCOUNT SHEET (listener: tap the corner photo;
  // library owner: "Switch account" row in the Account section)
  // ═════════════════════════════════════════════════════════
  void _openAccountSheet() {
    HapticFeedback.lightImpact();
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (sheetCtx) => Container(
        constraints:
            BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.85),
        decoration: const BoxDecoration(
            color: WerColors.charcoalRaised,
            borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(2))),
            const SizedBox(height: 18),
            GestureDetector(
              onTap: () {
                Navigator.pop(sheetCtx);
                _pickProfileImage();
              },
              child: Stack(alignment: Alignment.bottomRight, children: [
                _avatar(92),
                Container(
                    padding: const EdgeInsets.all(6),
                    decoration: const BoxDecoration(
                        shape: BoxShape.circle, color: WerColors.warmWhite),
                    child: const Icon(Icons.camera_alt_rounded,
                        size: 15, color: WerColors.charcoal)),
              ]),
            ),
            const SizedBox(height: 12),
            Text(_displayName,
                style: werHeader(fontSize: 18, color: WerColors.warmWhite)),
            if (_username.isNotEmpty)
              Text('@$_username', style: werBody(fontSize: 13, color: _sub)),
            Text(_email,
                style: werBody(fontSize: 12, color: Colors.white38)),
            const SizedBox(height: 10),
            _sheetRow(Icons.edit_outlined, 'Edit profile', () {
              Navigator.pop(sheetCtx);
              _openEditProfile();
            }),
            _sheetRow(Icons.qr_code_2_rounded, 'Share profile (QR)', () {
              Navigator.pop(sheetCtx);
              _showQR();
            }),
            const Divider(color: Colors.white12, height: 24),
            Align(
              alignment: Alignment.centerLeft,
              child: Text('ACCOUNTS',
                  style: werBody(
                      fontSize: 11,
                      color: _sub,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.2)),
            ),
            const SizedBox(height: 4),
            if (_savedAccounts.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text('No other accounts saved.',
                        style: werBody(fontSize: 13, color: _sub))),
              )
            else
              ..._savedAccounts.map((a) => _accountTile(a, sheetCtx)),
            _sheetRow(Icons.add_circle_outline_rounded, 'Add account', () {
              Navigator.pop(sheetCtx);
              Navigator.push(context,
                      MaterialPageRoute(builder: (_) => const SignupScreen()))
                  .then((_) => _loadSavedAccounts());
            }),
          ]),
        ),
      ),
    );
  }

  Widget _sheetRow(IconData icon, String title, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 13),
        child: Row(children: [
          Icon(icon, color: _sub, size: 22),
          const SizedBox(width: 14),
          Expanded(
              child: Text(title,
                  style: werBody(fontSize: 15, color: WerColors.warmWhite))),
          const Icon(Icons.chevron_right_rounded,
              color: Colors.white24, size: 20),
        ]),
      ),
    );
  }

  Widget _accountTile(SavedAccount a, BuildContext sheetCtx) {
    final url = a.avatarUrl;
    return InkWell(
      onTap: () {
        Navigator.pop(sheetCtx);
        _switchToAccount(a);
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Row(children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const LinearGradient(
                    colors: [WerColors.goldLight, WerColors.purple]),
                image: url != null
                    ? DecorationImage(
                        image: NetworkImage(url), fit: BoxFit.cover)
                    : null),
            child: url == null
                ? Center(
                    child: Text(
                        a.displayName.isNotEmpty
                            ? a.displayName[0].toUpperCase()
                            : 'W',
                        style: werBody(
                            color: Colors.black,
                            fontWeight: FontWeight.w800,
                            fontSize: 16)))
                : null,
          ),
          const SizedBox(width: 12),
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text(a.displayName,
                    style: werBody(
                        fontSize: 14,
                        color: WerColors.warmWhite,
                        fontWeight: FontWeight.w600),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
                Text(a.email,
                    style: werBody(fontSize: 11, color: _sub),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
              ])),
          IconButton(
            icon: const Icon(Icons.close_rounded, color: Colors.white38, size: 18),
            onPressed: () async {
              await AccountStorage.remove(a.uid);
              if (sheetCtx.mounted) Navigator.pop(sheetCtx);
              _loadSavedAccounts();
            },
          ),
        ]),
      ),
    );
  }

  // ═════════════════════════════════════════════════════════
  // BUILD
  // ═════════════════════════════════════════════════════════
  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (widget.mode == ProfileMode.studioHeader) return _studioHeader();
    // Settings no longer sit under My Catalog: they open from the header icon.
    if (widget.mode == ProfileMode.studioSettings) {
      return const SizedBox.shrink();
    }
    if (widget.mode == ProfileMode.settingsPage) return _settingsPage();
    if (widget.mode == ProfileMode.analytics) return _analyticsPage();
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    final isAnalytics = widget.mode == ProfileMode.analytics;
    final hasLibrary = _library != null;
    final topInset = MediaQuery.of(context).padding.top;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: RefreshIndicator(
        color: WerColors.gold,
        backgroundColor: WerColors.charcoalRaised,
        edgeOffset: topInset,
        onRefresh: () async {
          _loadUserData();
          await _loadLibrary();
        },
        child: ListView(
          physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics()),
          // Library owners: no top padding, so the cover reaches the very top.
          padding: EdgeInsets.only(top: isAnalytics ? 8 : topInset, bottom: 200),
          children: [
            if (isAnalytics) _analyticsBlock() else _header(),
            SizedBox(height: isAnalytics ? 4 : 20),

            // Roots wallet
            _row(Icons.account_balance_wallet_outlined, 'Roots Wallet',
                subtitle: '$_rootsBalance Roots',
                trailing: 'Top up',
                onTap: _openWallet),

            _section('My music'),
            _row(Icons.queue_music_rounded, 'Playlists'),
            _row(Icons.download_for_offline_outlined, 'Downloads'),

            _section('Following'),
            _row(Icons.people_outline_rounded, 'Artists',
                subtitle: '$_followingCount following',
                onTap: () => _push(_ProfileFollowingScreen(uid: uid))),
            _row(Icons.event_outlined, 'Events'),

            if (isAnalytics && hasLibrary) ...[
              _section('My library'),
              _row(Icons.sensors_rounded, 'Go live'),
              _row(Icons.payments_outlined, 'Earnings & Withdraw',
                  onTap: _openWallet),
            ],

            _section('Wallet'),
            _row(Icons.add_card_rounded, 'Top up', onTap: _openWallet),
            _row(Icons.send_rounded, 'Send Roots', onTap: _openWallet),
            _row(Icons.receipt_long_outlined, 'Transactions',
                onTap: _openWallet),

            _section('Account'),
            _row(Icons.edit_outlined, 'Edit profile',
                subtitle: _displayName.isEmpty ? null : _displayName,
                onTap: _openEditProfile),
            _row(Icons.photo_camera_outlined, 'Change account photo',
                onTap: _pickProfileImage),
            _row(Icons.qr_code_2_rounded, 'Share profile (QR)',
                onTap: _showQR),
            _row(Icons.switch_account_outlined, 'Switch account',
                subtitle: _email.isEmpty ? null : _email,
                onTap: _openAccountSheet),

            _section('Preferences'),
            _row(Icons.notifications_none_rounded, 'Notifications',
                onTap: () => _push(const NotificationsScreen())),
            _row(Icons.cleaning_services_outlined, 'Storage & Cache',
                onTap: () => _push(const _StorageScreen())),
            _row(Icons.block_outlined, 'Blocked artists',
                onTap: () => _push(const _BlockedArtistsScreen())),
            _row(Icons.privacy_tip_outlined, 'Privacy policy',
                onTap: _openPrivacy),
            _row(Icons.help_outline_rounded, 'Help & support',
                onTap: _openHelp),
            _row(Icons.logout_rounded, 'Log out',
                color: _errRed, onTap: _logOut, showChevron: false),
          ],
        ),
      ),
    );
  }

  // ── Analytics page: numbers only ─────────────────────────
  Widget _analyticsPage() {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: RefreshIndicator(
        color: WerColors.gold,
        backgroundColor: WerColors.charcoalRaised,
        onRefresh: () async {
          _loadUserData();
          await _loadLibrary();
        },
        child: ListView(
          physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics()),
          padding: const EdgeInsets.only(top: 8, bottom: 200),
          children: [
            _analyticsBlock(),
            if (_library != null) ...[
              _section('Money'),
              _row(Icons.payments_outlined, 'Earnings & Withdraw',
                  onTap: _openWallet),
            ],
          ],
        ),
      ),
    );
  }

  // ── Studio tab, bottom part: Settings in one dark green card ──
  Widget _greenLabel(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 4),
        child: Text(t,
            style: werBody(
                fontSize: 12,
                color: const Color(0xFF9FC9B3),
                fontWeight: FontWeight.w700)),
      );

  Widget _greenRow(IconData icon, String title,
      {String? subtitle,
      Color? color,
      VoidCallback? onTap,
      bool showChevron = true}) {
    return Column(mainAxisSize: MainAxisSize.min, children: [
      const Divider(height: 1, thickness: 0.5, color: Color(0xFF2E5240)),
      InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
          child: Row(children: [
            Icon(icon, color: color ?? const Color(0xFF9FC9B3), size: 21),
            const SizedBox(width: 14),
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  Text(title,
                      style: werBody(
                          fontSize: 14.5,
                          color: color ?? WerColors.warmWhite,
                          fontWeight: FontWeight.w500)),
                  if (subtitle != null)
                    Text(subtitle,
                        style: werBody(
                            fontSize: 12, color: const Color(0xFF9FC9B3))),
                ])),
            if (showChevron)
              const Icon(Icons.chevron_right_rounded,
                  color: Color(0xFF9FC9B3), size: 20),
          ]),
        ),
      ),
    ]);
  }

  Future<void> _openSettings() async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => Scaffold(
      backgroundColor: WerColors.charcoal,
      appBar: AppBar(
          backgroundColor: WerColors.charcoal,
          foregroundColor: WerColors.warmWhite,
          elevation: 0),
      body: const ProfileScreen(mode: ProfileMode.settingsPage),
    )));
    // Pick up any changes made inside Settings
    if (mounted) {
      _loadUserData();
      await _loadLibrary();
    }
  }

  Widget _settingsPage() {
    return ListView(
      padding: const EdgeInsets.only(bottom: 60),
      children: [_studioSettings()],
    );
  }

  Widget _studioSettings() {
    if (_library == null) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      padding: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(
          color: const Color(0xFF1F3A2E),
          borderRadius: BorderRadius.circular(22)),
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 0),
          child: Align(
              alignment: Alignment.centerLeft,
              child: Text('Settings',
                  style: werHeader(fontSize: 18, color: WerColors.warmWhite))),
        ),
        _greenLabel('Account'),
        _greenRow(Icons.mic_none_rounded, 'Edit Studio profile',
            subtitle: 'Cover, photo and bio', onTap: _openEditStudio),
        _greenRow(Icons.edit_outlined, 'Edit profile',
            subtitle: _displayName.isEmpty ? null : _displayName,
            onTap: _openEditProfile),
        _greenRow(Icons.photo_camera_outlined, 'Change account photo',
            onTap: _pickProfileImage),
        _greenRow(Icons.qr_code_2_rounded, 'Share profile (QR)',
            onTap: _showQR),
        _greenRow(Icons.switch_account_outlined, 'Switch account',
            subtitle: _email.isEmpty ? null : _email,
            onTap: _openAccountSheet),
        _greenLabel('Preferences'),
        _greenRow(Icons.notifications_none_rounded, 'Notifications',
            onTap: () => _push(const NotificationsScreen())),
        _greenRow(Icons.cleaning_services_outlined, 'Storage & Cache',
            onTap: () => _push(const _StorageScreen())),
        _greenRow(Icons.block_outlined, 'Blocked and muted artists',
            onTap: () => _push(const _BlockedArtistsScreen())),
        _greenRow(Icons.privacy_tip_outlined, 'Privacy policy',
            onTap: _openPrivacy),
        _greenRow(Icons.help_outline_rounded, 'Help & support',
            onTap: _openHelp),
        _greenRow(Icons.logout_rounded, 'Log out',
            color: _errRed, onTap: _logOut, showChevron: false),
      ]),
    );
  }

  // ── Studio tab, top part (artists) ──────────────────────
  Widget _studioHeader() {
    final topInset = MediaQuery.of(context).padding.top;
    if (_library == null) {
      return SizedBox(
          height: 220 + topInset,
          child: Center(
              child: _libLoaded
                  ? const SizedBox.shrink()
                  : const CircularProgressIndicator(
                      color: WerColors.gold, strokeWidth: 2)));
    }
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Stack(children: [
        _libraryHero(),
        // equaliser icon, top right: all settings
        Positioned(
          top: topInset + 6,
          right: 6,
          child: IconButton(
            tooltip: 'Settings',
            onPressed: _openSettings,
            icon: const Icon(Icons.tune_rounded,
                color: WerColors.warmWhite, size: 24),
          ),
        ),
      ]),
      _studioAbout(),
      const SizedBox(height: 4),
      _row(Icons.account_balance_wallet_outlined, 'Roots Wallet',
          subtitle: 'Top up · Send Roots · Transactions', onTap: _openWallet),
      _followingAvatars(uid),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
        child: NeonButton(
            label: 'Analytics',
            icon: Icons.show_chart_rounded,
            onTap: _openAnalytics),
      ),
    ]);
  }

  // Bio and details under the name: type, town, main genre, bio
  Widget _studioAbout() {
    final lib = _library;
    if (lib == null) return const SizedBox(height: 8);
    String t(String k) => (lib[k] ?? '').toString().trim();
    final bio = t('bio').isNotEmpty ? t('bio') : _bio.trim();
    final town = t('based_town');
    final district = t('based_district');
    final details = <String>[
      t('type') == 'label' ? 'Label' : 'Artist',
      if (town.isNotEmpty)
        (district.isNotEmpty && district.toLowerCase() != town.toLowerCase())
            ? '$town, $district'
            : town,
      if (t('main_genre').isNotEmpty) t('main_genre'),
      if (t('label_name').isNotEmpty) t('label_name'),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final d in details)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                  color: WerColors.charcoalRaised,
                  borderRadius: BorderRadius.circular(20)),
              child: Text(d,
                  style: werBody(
                      fontSize: 12,
                      color: WerColors.warmWhite,
                      fontWeight: FontWeight.w500)),
            ),
        ]),
        if (bio.isNotEmpty) ...[
          const SizedBox(height: 10),
          GestureDetector(
            onTap: () => setState(() => _bioOpen = !_bioOpen),
            child: Text(bio,
                maxLines: _bioOpen ? null : 3,
                overflow: _bioOpen ? TextOverflow.visible : TextOverflow.ellipsis,
                style: werBody(fontSize: 13.5, color: _sub).copyWith(height: 1.45)),
          ),
        ] else
          GestureDetector(
            onTap: _openEditStudio,
            child: Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text('Add a bio so listeners know your story',
                  style: werBody(fontSize: 13, color: WerColors.gold)),
            ),
          ),
      ]),
    );
  }

  // Row of round avatars: the artists this person follows.
  // Scrolls sideways. With nobody followed it invites you to start.
  Widget _followingAvatars(String uid) {
    _followedFuture ??= FollowedArtists.load(uid);
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _followedFuture,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting && !snap.hasData) {
          return const SizedBox(height: 24);
        }
        final artists = snap.data ?? [];
        if (artists.isEmpty) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: _openArtists,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                decoration: BoxDecoration(
                  color: WerColors.charcoalRaised,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(children: [
                  const Icon(Icons.person_add_alt_1_rounded,
                      color: _sub, size: 22),
                  const SizedBox(width: 14),
                  Expanded(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                        Text("You're following 0",
                            style: werBody(
                                fontSize: 14,
                                color: WerColors.warmWhite,
                                fontWeight: FontWeight.w600)),
                        Text('Start following artists',
                            style: werBody(fontSize: 12, color: _sub)),
                      ])),
                  const Icon(Icons.chevron_right_rounded,
                      color: Colors.white38, size: 20),
                ]),
              ),
            ),
          );
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
            child: Row(children: [
              Expanded(
                  child: Text('FOLLOWING',
                      style: werBody(
                          fontSize: 11,
                          color: _sub,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.2))),
              GestureDetector(
                onTap: () => _push(_ProfileFollowingScreen(uid: uid)),
                child: Text('See all',
                    style: werBody(
                        fontSize: 12,
                        color: WerColors.gold,
                        fontWeight: FontWeight.w600)),
              ),
            ]),
          ),
          SizedBox(
            height: 82,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.symmetric(horizontal: 20),
              itemCount: artists.length + 1,
              separatorBuilder: (_, __) => const SizedBox(width: 14),
              itemBuilder: (_, i) {
                if (i == artists.length) {
                  return GestureDetector(
                    onTap: _openArtists,
                    child: SizedBox(
                      width: 56,
                      child: Column(children: [
                        Container(
                          width: 54,
                          height: 54,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white24),
                          ),
                          child: const Icon(Icons.add_rounded,
                              color: WerColors.warmWhite, size: 24),
                        ),
                        const SizedBox(height: 4),
                        Text('Find',
                            style: werBody(fontSize: 11, color: _sub)),
                      ]),
                    ),
                  );
                }
                final a = artists[i];
                final name = (a['display_name'] as String?) ?? 'Artist';
                final photo = a['photo_url'] as String?;
                return GestureDetector(
                  onTap: () => _openArtistSongs(a),
                  onLongPress: () => _artistMenu(a),
                  child: SizedBox(
                    width: 56,
                    child: Column(children: [
                      Container(
                        width: 54,
                        height: 54,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: WerColors.charcoalCard,
                          image: photo != null && photo.isNotEmpty
                              ? DecorationImage(
                                  image: NetworkImage(photo),
                                  fit: BoxFit.cover)
                              : null,
                        ),
                        child: (photo == null || photo.isEmpty)
                            ? Center(
                                child: Text(
                                    name.isNotEmpty
                                        ? name[0].toUpperCase()
                                        : 'W',
                                    style: werBody(
                                        color: WerColors.warmWhite,
                                        fontWeight: FontWeight.w800,
                                        fontSize: 18)))
                            : null,
                      ),
                      const SizedBox(height: 4),
                      Text(name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: werBody(fontSize: 11, color: _sub)),
                    ]),
                  ),
                );
              },
            ),
          ),
        ]);
      },
    );
  }

  // ── Analytics numbers (artists) ─────────────────────────
  Widget _analyticsBlock() {
    Widget card(String value, String label) => Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 14),
            decoration: BoxDecoration(
                color: WerColors.charcoalRaised,
                borderRadius: BorderRadius.circular(14)),
            child: Column(children: [
              Text(value,
                  style: werHeader(fontSize: 20, color: WerColors.warmWhite)),
              const SizedBox(height: 2),
              Text(label, style: werBody(fontSize: 11, color: _sub)),
            ]),
          ),
        );
    final top = [..._libRows]
      ..sort((a, b) => ((b['plays'] ?? 0) as num).compareTo((a['plays'] ?? 0) as num));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _section('Analytics'),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: Row(children: [
          card('$_libSongs', 'Songs'),
          const SizedBox(width: 8),
          card('$_libPlays', 'Plays'),
          const SizedBox(width: 8),
          card('$_followersCount', 'Followers'),
          const SizedBox(width: 8),
          card('$_rootsBalance', 'Roots'),
        ]),
      ),
      if (top.isNotEmpty) ...[
        _section('Top songs'),
        for (final r in top.take(5))
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 7),
            child: Row(children: [
              Expanded(
                  child: Text((r['title'] ?? 'Unknown').toString(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: werBody(
                          fontSize: 14, color: WerColors.warmWhite))),
              Text('${r['plays'] ?? 0} plays',
                  style: werBody(fontSize: 12, color: _sub)),
            ]),
          ),
      ],
    ]);
  }

  // ── Listener header: name + username on the left, avatar on the right ──
  Widget _header() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_displayName.isEmpty ? 'Profile' : _displayName,
                style: werHeader(fontSize: 26, color: WerColors.warmWhite),
                maxLines: 1,
                overflow: TextOverflow.ellipsis),
            if (_username.isNotEmpty)
              Text('@$_username', style: werBody(fontSize: 13, color: _sub)),
          ]),
        ),
        GestureDetector(onTap: _openAccountSheet, child: _avatar(46)),
      ]),
    );
  }

  Widget _avatar(double size) {
    final url = _photoUrl;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient:
            const LinearGradient(colors: [WerColors.goldLight, WerColors.purple]),
        image: url != null && url.isNotEmpty
            ? DecorationImage(image: NetworkImage(url), fit: BoxFit.cover)
            : null,
      ),
      child: _isUploading
          ? Container(
              decoration: const BoxDecoration(
                  shape: BoxShape.circle, color: Colors.black54),
              child: const Center(
                  child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                          color: WerColors.gold, strokeWidth: 2))))
          : (url == null || url.isEmpty)
              ? Center(
                  child: Text(
                      _displayName.isNotEmpty
                          ? _displayName[0].toUpperCase()
                          : 'W',
                      style: werBody(
                          color: Colors.black,
                          fontWeight: FontWeight.w800,
                          fontSize: size * 0.4)))
              : null,
    );
  }

  // ── Library hero: full-bleed cover up to the top of the screen,
  //    artist name on the cover, centred photo, Songs / Roots / Followers ──
  Widget _libraryHero() {
    final lib = _library!;
    String? pick(List<String> keys) {
      for (final k in keys) {
        final v = lib[k];
        if (v is String && v.isNotEmpty) return v;
      }
      return null;
    }

    final topInset = MediaQuery.of(context).padding.top;
    final cover = pick(['cover_url', 'cover_photo_url', 'banner_url']);
    String? photo =
        pick(['photo_url', 'avatar_url', 'profile_photo_url', 'image_url']);
    if (photo == null && _photoUrl != null && _photoUrl!.isNotEmpty) {
      photo = _photoUrl;
    }
    final name = (lib['stage_name'] ?? _displayName).toString();
    final from = (lib['from_label'] ?? '').toString();

    Widget stat(String value, String label) => Column(children: [
          Text(value,
              style: werHeader(fontSize: 17, color: WerColors.warmWhite)),
          Text(label, style: werBody(fontSize: 11, color: _sub)),
        ]);

    Widget fallbackCover() => Container(
        decoration: const BoxDecoration(
            gradient: LinearGradient(
                colors: [WerColors.charcoalRaised, Color(0xFF3A2A2A)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight)));

    return SizedBox(
      height: 310 + topInset,
      child: Stack(children: [
        // cover photo, edge to edge
        Positioned.fill(
            child: cover != null
                ? Image.network(cover,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => fallbackCover())
                : fallbackCover()),
        // soft dark band at the top so the name and status bar stay readable
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: topInset + 110,
          child: const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xAA000000), Colors.transparent],
              ),
            ),
          ),
        ),
        // fade into the page at the bottom
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: const [0.0, 0.5, 1.0],
                colors: [
                  Colors.transparent,
                  WerColors.charcoal.withOpacity(0.7),
                  WerColors.charcoal,
                ],
              ),
            ),
          ),
        ),
        // artist name (instead of the username)
        Positioned(
          top: topInset + 16,
          left: 20,
          right: 64,
          child: Text(name,
              style: werHeader(fontSize: 28, color: WerColors.warmWhite)
                  .copyWith(shadows: const [
                Shadow(color: Colors.black54, blurRadius: 10)
              ]),
              maxLines: 1,
              overflow: TextOverflow.ellipsis),
        ),
        // photo, place, stats
        Positioned(
          left: 16,
          right: 16,
          bottom: 14,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 84,
              height: 84,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const LinearGradient(
                    colors: [WerColors.goldLight, WerColors.purple]),
                border: Border.all(color: WerColors.charcoal, width: 3),
                image: photo != null
                    ? DecorationImage(
                        image: NetworkImage(photo), fit: BoxFit.cover)
                    : null,
              ),
              child: photo == null
                  ? Center(
                      child: Text(name.isNotEmpty ? name[0].toUpperCase() : 'W',
                          style: werBody(
                              color: Colors.black,
                              fontWeight: FontWeight.w800,
                              fontSize: 30)))
                  : null,
            ),
            if (from.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(from, style: werBody(fontSize: 12, color: _sub)),
            ],
            const SizedBox(height: 12),
            Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
              stat('$_libSongs', 'Songs'),
              stat('$_rootsBalance', 'Roots'),
              stat('$_followersCount', 'Followers'),
            ]),
          ]),
        ),
      ]),
    );
  }

  // ── Flat rows (no boxes, tappable everywhere) ──
  Widget _section(String title) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 26, 20, 4),
        child: Text(title.toUpperCase(),
            style: werBody(
                fontSize: 11,
                color: _sub,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.2)),
      );

  Widget _row(IconData icon, String title,
      {String? subtitle,
      String? trailing,
      Color? color,
      VoidCallback? onTap,
      bool showChevron = true}) {
    return InkWell(
      onTap: onTap ?? () => _toast('$title is coming soon'),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
        child: Row(children: [
          Icon(icon, color: color ?? _sub, size: 22),
          const SizedBox(width: 14),
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text(title,
                    style: werBody(
                        fontSize: 15,
                        color: color ?? WerColors.warmWhite,
                        fontWeight: FontWeight.w500)),
                if (subtitle != null)
                  Text(subtitle, style: werBody(fontSize: 12, color: _sub)),
              ])),
          if (trailing != null)
            Text(trailing,
                style: werBody(
                    fontSize: 13,
                    color: WerColors.gold,
                    fontWeight: FontWeight.w700))
          else if (showChevron)
            const Icon(Icons.chevron_right_rounded,
                color: Colors.white24, size: 20),
        ]),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// LOADERS for Liked songs / Play history
// A deleted song is simply not found, so it never shows here.
// ─────────────────────────────────────────────────────────────
Future<List<Map<String, dynamic>>> _songsByIds(List<dynamic> ids) async {
  if (ids.isEmpty) return [];
  final rows = await Supabase.instance.client
      .from('songs')
      .select()
      .inFilter('id', ids);
  final byId = {
    for (final r in List<Map<String, dynamic>>.from(rows)) r['id']: r
  };
  // keep the order of ids, skip deleted songs and blocked artists
  return [
    for (final id in ids)
      if (byId[id] != null && BlockService.allows(byId[id]!)) byId[id]!
  ];
}

Future<List<Map<String, dynamic>>> _loadLiked() async {
  final uid = FirebaseAuth.instance.currentUser?.uid;
  if (uid == null) return [];
  final likes = await Supabase.instance.client
      .from('song_likes')
      .select('song_id')
      .eq('user_id', uid);
  final ids = (likes as List).map((r) => r['song_id']).toList();
  return _songsByIds(ids);
}

Future<List<Map<String, dynamic>>> _loadHistory() async {
  final uid = FirebaseAuth.instance.currentUser?.uid;
  if (uid == null) return [];
  final db = Supabase.instance.client;
  List events;
  try {
    events = await db
        .from('play_events')
        .select('song_id')
        .eq('user_id', uid)
        .order('created_at', ascending: false)
        .limit(150);
  } catch (_) {
    events = await db
        .from('play_events')
        .select('song_id')
        .eq('user_id', uid)
        .limit(150);
  }
  final seen = <dynamic>{};
  final ids = <dynamic>[];
  for (final e in events) {
    final id = e['song_id'];
    if (id != null && seen.add(id)) ids.add(id);
    if (ids.length >= 50) break;
  }
  return _songsByIds(ids);
}

// ─────────────────────────────────────────────────────────────
// A simple list of songs (Liked songs, Play history). Tap to play.
// ─────────────────────────────────────────────────────────────
class _SongsListScreen extends StatefulWidget {
  final String title;
  final String emptyText;
  final Future<List<Map<String, dynamic>>> Function() loader;
  const _SongsListScreen(
      {required this.title, required this.emptyText, required this.loader});
  @override
  State<_SongsListScreen> createState() => _SongsListScreenState();
}

class _SongsListScreenState extends State<_SongsListScreen> {
  late Future<List<Map<String, dynamic>>> _future;

  @override
  void initState() {
    super.initState();
    _future = widget.loader();
  }

  void _play(List<Map<String, dynamic>> songs, int tapped) {
    final items = <MediaItem>[];
    var start = 0;
    for (var i = 0; i < songs.length; i++) {
      final s = songs[i];
      final url = (s['url'] ?? '').toString();
      if (url.isEmpty) continue;
      if (i == tapped) start = items.length;
      final cover = (s['cover_url'] ?? '').toString();
      items.add(MediaItem(
        id: url,
        title: (s['title'] ?? 'Unknown').toString(),
        artist: (s['artist'] ?? '').toString(),
        artUri: cover.isEmpty ? null : Uri.tryParse(cover),
        extras: {'songId': s['id'], 'genre': s['genre']},
      ));
    }
    if (items.isEmpty) return;
    audioHandler.playFromList(items, start);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: WerColors.charcoal,
      appBar: AppBar(
        backgroundColor: WerColors.charcoal,
        elevation: 0,
        iconTheme: const IconThemeData(color: WerColors.warmWhite),
        title: Text(widget.title,
            style: werHeader(fontSize: 18, color: WerColors.warmWhite)),
      ),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const Center(
                child: CircularProgressIndicator(
                    color: WerColors.gold, strokeWidth: 2));
          }
          if (snap.hasError) {
            return Center(
                child: Text("Couldn't load. Try again later",
                    style: werBody(color: _errRed)));
          }
          final songs = snap.data ?? [];
          if (songs.isEmpty) {
            return Center(
                child: Text(widget.emptyText,
                    style: werBody(color: _sub, fontSize: 13)));
          }
          return ListView.builder(
            padding: const EdgeInsets.only(bottom: 160),
            itemCount: songs.length,
            itemBuilder: (_, i) {
              final s = songs[i];
              final cover = (s['cover_url'] ?? '').toString();
              return Column(mainAxisSize: MainAxisSize.min, children: [
                InkWell(
                  onTap: () => _play(songs, i),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    child: Row(children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: cover.isNotEmpty
                            ? Image.network(cover,
                                width: 52,
                                height: 52,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => _coverBox())
                            : _coverBox(),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                        Text((s['title'] ?? 'Unknown').toString(),
                            style: werBody(
                                fontSize: 14,
                                color: WerColors.warmWhite,
                                fontWeight: FontWeight.w700),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis),
                        Text((s['artist'] ?? '').toString(),
                            style: werBody(fontSize: 12, color: _sub),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis),
                      ])),
                    ]),
                  ),
                ),
                const Divider(
                    height: 1,
                    thickness: 0.6,
                    indent: 80,
                    endIndent: 16,
                    color: Colors.white12),
              ]);
            },
          );
        },
      ),
    );
  }

  Widget _coverBox() => Container(
      width: 52,
      height: 52,
      decoration: BoxDecoration(
          gradient: LinearGradient(colors: [
            WerColors.gold.withOpacity(0.4),
            WerColors.purple.withOpacity(0.6)
          ]),
          borderRadius: BorderRadius.circular(10)),
      child: const Icon(Icons.music_note, color: WerColors.gold, size: 24));
}

// ─────────────────────────────────────────────────────────────
// Used by the Library tab: Liked songs and Play history
// ─────────────────────────────────────────────────────────────
Future<List<Map<String, dynamic>>> loadLikedSongs() => _loadLiked();
Future<List<Map<String, dynamic>>> loadPlayHistory() => _loadHistory();

class SongsListBody extends StatefulWidget {
  final String emptyText;
  final Future<List<Map<String, dynamic>>> Function() loader;
  const SongsListBody({super.key, required this.emptyText, required this.loader});
  @override
  State<SongsListBody> createState() => _SongsListBodyState();
}

class _SongsListBodyState extends State<SongsListBody> {
  late Future<List<Map<String, dynamic>>> _future;

  @override
  void initState() {
    super.initState();
    _future = widget.loader();
  }

  void _play(List<Map<String, dynamic>> songs, int tapped) {
    final items = <MediaItem>[];
    var start = 0;
    for (var i = 0; i < songs.length; i++) {
      final s = songs[i];
      final url = (s['url'] ?? '').toString();
      if (url.isEmpty) continue;
      if (i == tapped) start = items.length;
      final cover = (s['cover_url'] ?? '').toString();
      items.add(MediaItem(
        id: url,
        title: (s['title'] ?? 'Unknown').toString(),
        artist: (s['artist'] ?? '').toString(),
        artUri: cover.isEmpty ? null : Uri.tryParse(cover),
        extras: {'songId': s['id'], 'genre': s['genre']},
      ));
    }
    if (items.isEmpty) return;
    audioHandler.playFromList(items, start);
  }

  Widget _coverBox() => Container(
      width: 52,
      height: 52,
      decoration: BoxDecoration(
          color: WerColors.charcoalCard,
          borderRadius: BorderRadius.circular(10)),
      child: const Icon(Icons.music_note_rounded,
          color: WerColors.beigeDim, size: 24));

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(
              child: CircularProgressIndicator(
                  color: WerColors.gold, strokeWidth: 2));
        }
        if (snap.hasError) {
          return Center(
              child: Text("Couldn't load. Try again later",
                  style: werBody(color: _errRed)));
        }
        final songs = snap.data ?? [];
        if (songs.isEmpty) {
          return Center(
              child: Text(widget.emptyText,
                  style: werBody(color: _sub, fontSize: 13)));
        }
        return ListView.builder(
          padding: const EdgeInsets.only(bottom: 160),
          itemCount: songs.length,
          itemBuilder: (_, i) {
            final s = songs[i];
            final cover = (s['cover_url'] ?? '').toString();
            return Column(mainAxisSize: MainAxisSize.min, children: [
              InkWell(
                onTap: () => _play(songs, i),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Row(children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: cover.isNotEmpty
                          ? Image.network(cover,
                              width: 52,
                              height: 52,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => _coverBox())
                          : _coverBox(),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                      Text((s['title'] ?? 'Unknown').toString(),
                          style: werBody(
                              fontSize: 14,
                              color: WerColors.warmWhite,
                              fontWeight: FontWeight.w700),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis),
                      Text((s['artist'] ?? '').toString(),
                          style: werBody(fontSize: 12, color: _sub),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis),
                    ])),
                  ]),
                ),
              ),
              const Divider(
                  height: 1,
                  thickness: 0.6,
                  indent: 80,
                  endIndent: 16,
                  color: Colors.white12),
            ]);
          },
        );
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────
// FOLLOWING LIST — real data from FollowService
// ─────────────────────────────────────────────────────────────
class _ProfileFollowingScreen extends StatefulWidget {
  final String uid;
  const _ProfileFollowingScreen({required this.uid});
  @override
  State<_ProfileFollowingScreen> createState() =>
      _ProfileFollowingScreenState();
}

class _ProfileFollowingScreenState extends State<_ProfileFollowingScreen> {
  late Future<List<Map<String, dynamic>>> _future;

  @override
  void initState() {
    super.initState();
    _future = FollowedArtists.load(widget.uid);
  }

  void _reload() => setState(() => _future = FollowedArtists.load(widget.uid));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: WerColors.charcoal,
      appBar: AppBar(
        backgroundColor: WerColors.charcoal,
        elevation: 0,
        iconTheme: const IconThemeData(color: WerColors.warmWhite),
        title: Text('Following',
            style: werHeader(fontSize: 18, color: WerColors.warmWhite)),
      ),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const Center(
                child: CircularProgressIndicator(
                    color: WerColors.gold, strokeWidth: 2));
          }
          final artists = snap.data ?? [];
          if (artists.isEmpty) {
            return Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text("You're following 0", style: werBody(color: _sub)),
              const SizedBox(height: 14),
              GestureDetector(
                onTap: () async {
                  await Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const ArtistsScreen()));
                  _reload();
                },
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                  decoration: BoxDecoration(
                      color: WerColors.warmWhite,
                      borderRadius: BorderRadius.circular(24)),
                  child: Text('Start following',
                      style: werBody(
                          color: WerColors.charcoal,
                          fontWeight: FontWeight.w700,
                          fontSize: 13)),
                ),
              ),
            ]));
          }
          return ListView.builder(
            itemCount: artists.length,
            itemBuilder: (_, i) {
              final a = artists[i];
              final name = (a['display_name'] as String?) ?? 'Artist';
              final photo = a['photo_url'] as String?;
              final hasPhoto = photo != null && photo.isNotEmpty;
              final town = (a['based_town'] ?? '').toString();
              return ListTile(
                onTap: () async {
                  await openFollowedProfile(context, a);
                  _reload();
                },
                onLongPress: () async {
                  if (await showFollowedArtistMenu(context, a)) _reload();
                },
                leading: Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: WerColors.charcoalCard,
                        image: hasPhoto
                            ? DecorationImage(
                                image: NetworkImage(photo!), fit: BoxFit.cover)
                            : null),
                    child: !hasPhoto
                        ? Center(
                            child: Text(
                                name.isNotEmpty ? name[0].toUpperCase() : 'W',
                                style: werBody(
                                    color: WerColors.warmWhite,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 16)))
                        : null),
                title: Text(name,
                    style: werBody(
                        color: WerColors.warmWhite,
                        fontWeight: FontWeight.w600)),
                subtitle: Text(
                    town.isEmpty
                        ? FollowedArtists.kind(a)
                        : '${FollowedArtists.kind(a)} · $town',
                    style: werBody(color: _sub, fontSize: 12)),
                trailing: IconButton(
                  icon: const Icon(Icons.more_vert, color: _sub),
                  onPressed: () async {
                    if (await showFollowedArtistMenu(context, a)) _reload();
                  },
                ),
              );
            },
          );
        },
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// SMALL SHEETS / DIALOGS
// ─────────────────────────────────────────────────────────────
class _AvatarPreviewDialog extends StatelessWidget {
  final File file;
  const _AvatarPreviewDialog({required this.file});
  @override
  Widget build(BuildContext context) => AlertDialog(
      backgroundColor: WerColors.charcoalRaised,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Text('Preview Photo',
          style: werHeader(fontSize: 16, color: WerColors.warmWhite)),
      content: ClipOval(
          child: Image.file(file, width: 180, height: 180, fit: BoxFit.cover)),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text('Retake', style: werBody(color: _sub))),
        GestureDetector(
            onTap: () => Navigator.pop(context, true),
            child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                decoration: goldButtonDecoration(radius: 20),
                child: Text('Save',
                    style: werBody(
                        color: Colors.black, fontWeight: FontWeight.w700)))),
      ]);
}

class _QRSheet extends StatelessWidget {
  final String uid, name, username;
  const _QRSheet(
      {required this.uid, required this.name, required this.username});
  @override
  Widget build(BuildContext context) {
    return Container(
        padding: const EdgeInsets.all(28),
        decoration: const BoxDecoration(
            color: WerColors.charcoalRaised,
            borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(2))),
          const SizedBox(height: 20),
          Text('Scan to follow $name',
              style: werHeader(fontSize: 16, color: WerColors.warmWhite)),
          const SizedBox(height: 20),
          Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                  color: Colors.white, borderRadius: BorderRadius.circular(20)),
              child: QrImageView(
                  data: 'wer://profile/$uid?name=$name&username=$username',
                  size: 180,
                  version: QrVersions.auto)),
          const SizedBox(height: 14),
          Text('@$username', style: werBody(color: _sub, fontSize: 13)),
          const SizedBox(height: 16),
          GestureDetector(
              onTap: () {
                Clipboard.setData(
                    ClipboardData(text: 'https://wer.app/profile/$uid'));
                Navigator.pop(context);
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                    content: Text('Profile link copied'),
                    behavior: SnackBarBehavior.floating));
              },
              child: Container(
                  width: double.infinity,
                  height: 46,
                  decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.07),
                      borderRadius: BorderRadius.circular(30),
                      border: Border.all(color: Colors.white24)),
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    const Icon(Icons.copy, color: Colors.white, size: 16),
                    const SizedBox(width: 8),
                    Text('Copy Profile Link',
                        style: werBody(
                            color: Colors.white, fontWeight: FontWeight.w600)),
                  ]))),
          const SizedBox(height: 8),
        ]));
  }
}

class _EditProfileSheet extends StatefulWidget {
  final String displayName, username, bio;
  final Future<void> Function(String, String, String) onSave;
  const _EditProfileSheet(
      {required this.displayName,
      required this.username,
      required this.bio,
      required this.onSave});
  @override
  State<_EditProfileSheet> createState() => _EditProfileSheetState();
}

class _EditProfileSheetState extends State<_EditProfileSheet> {
  late final TextEditingController _name, _username, _bio;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.displayName);
    _username = TextEditingController(text: widget.username);
    _bio = TextEditingController(text: widget.bio);
  }

  @override
  void dispose() {
    _name.dispose();
    _username.dispose();
    _bio.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: Container(
            padding: const EdgeInsets.all(20),
            decoration: const BoxDecoration(
                color: WerColors.charcoalRaised,
                borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                      color: Colors.white24,
                      borderRadius: BorderRadius.circular(2))),
              const SizedBox(height: 16),
              Text('Edit Profile',
                  style: werHeader(fontSize: 16, color: WerColors.warmWhite)),
              const SizedBox(height: 16),
              _f('Display Name', _name),
              const SizedBox(height: 10),
              _f('Username', _username),
              const SizedBox(height: 10),
              _f('Bio', _bio, maxLines: 3),
              const SizedBox(height: 16),
              GestureDetector(
                  onTap: _saving
                      ? null
                      : () async {
                          setState(() => _saving = true);
                          await widget.onSave(
                              _name.text, _username.text, _bio.text);
                          if (mounted) Navigator.pop(context);
                        },
                  child: Container(
                      height: 50,
                      width: double.infinity,
                      decoration: goldButtonDecoration(radius: 30),
                      child: Center(
                          child: _saving
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                      color: Colors.black, strokeWidth: 2))
                              : Text('Save',
                                  style: werBody(
                                      color: Colors.black,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 15))))),
              const SizedBox(height: 8),
            ])));
  }

  Widget _f(String hint, TextEditingController ctrl, {int maxLines = 1}) =>
      TextField(
          controller: ctrl,
          maxLines: maxLines,
          style: werBody(color: Colors.white),
          decoration: InputDecoration(
              hintText: hint,
              hintStyle: werBody(color: Colors.white38),
              filled: true,
              fillColor: Colors.white.withOpacity(0.07),
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none),
              focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide:
                      BorderSide(color: WerColors.gold.withOpacity(0.5)))));
}

class _PasswordPromptSheet extends StatelessWidget {
  final SavedAccount account;
  final TextEditingController controller;
  final Function(String) onConfirm;
  const _PasswordPromptSheet(
      {required this.account,
      required this.controller,
      required this.onConfirm});
  @override
  Widget build(BuildContext context) => Container(
      padding: EdgeInsets.fromLTRB(
          24, 16, 24, MediaQuery.of(context).viewInsets.bottom + 36),
      decoration: const BoxDecoration(
          color: WerColors.charcoalRaised,
          borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
                color: Colors.white24, borderRadius: BorderRadius.circular(2))),
        const SizedBox(height: 20),
        Text('Switch to ${account.displayName}',
            style: werHeader(fontSize: 16, color: WerColors.warmWhite)),
        const SizedBox(height: 4),
        Text(account.email, style: werBody(color: _sub, fontSize: 12)),
        const SizedBox(height: 20),
        TextField(
            controller: controller,
            obscureText: true,
            style: werBody(color: Colors.white),
            decoration: InputDecoration(
                hintText: 'Enter password',
                hintStyle: werBody(color: Colors.white38),
                filled: true,
                fillColor: Colors.white.withOpacity(0.07),
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide.none),
                focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: const BorderSide(color: WerColors.gold)))),
        const SizedBox(height: 16),
        GestureDetector(
            onTap: () => onConfirm(controller.text),
            child: Container(
                width: double.infinity,
                height: 50,
                decoration: goldButtonDecoration(radius: 30),
                child: Center(
                    child: Text('Switch Account',
                        style: werBody(
                            color: Colors.black,
                            fontWeight: FontWeight.w700,
                            fontSize: 14))))),
        const SizedBox(height: 10),
        GestureDetector(
            onTap: () => Navigator.pop(context),
            child: Container(
                width: double.infinity,
                height: 46,
                decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.07),
                    borderRadius: BorderRadius.circular(30),
                    border: Border.all(color: Colors.white24)),
                child: Center(
                    child: Text('Cancel',
                        style: werBody(
                            color: Colors.white70,
                            fontWeight: FontWeight.w500,
                            fontSize: 14))))),
      ]));
}

// ─────────────────────────────────────────────────────────────
// STORAGE & CACHE
// ─────────────────────────────────────────────────────────────
class _StorageScreen extends StatefulWidget {
  const _StorageScreen();
  @override
  State<_StorageScreen> createState() => _StorageScreenState();
}

class _StorageScreenState extends State<_StorageScreen> {
  int _bytes = 0;
  bool _loading = true;
  bool _clearing = false;

  @override
  void initState() {
    super.initState();
    _measure();
  }

  Future<void> _measure() async {
    int total = 0;
    try {
      final dir = await getTemporaryDirectory();
      if (await dir.exists()) {
        await for (final e in dir.list(recursive: true, followLinks: false)) {
          if (e is File) {
            try {
              total += await e.length();
            } catch (_) {}
          }
        }
      }
    } catch (_) {}
    if (mounted) {
      setState(() {
        _bytes = total;
        _loading = false;
      });
    }
  }

  Future<void> _clear() async {
    HapticFeedback.mediumImpact();
    setState(() => _clearing = true);
    try {
      final dir = await getTemporaryDirectory();
      if (await dir.exists()) {
        await for (final e in dir.list(followLinks: false)) {
          try {
            await e.delete(recursive: true);
          } catch (_) {}
        }
      }
      imageCache.clear();
      imageCache.clearLiveImages();
    } catch (_) {}
    await _measure();
    if (!mounted) return;
    setState(() => _clearing = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: const Text('Cache cleared',
          style: TextStyle(color: _ok, fontWeight: FontWeight.w600)),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ));
  }

  String _fmt(int b) {
    if (b < 1024) return '$b B';
    if (b < 1024 * 1024) return '${(b / 1024).toStringAsFixed(1)} KB';
    return '${(b / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: WerColors.charcoal,
      appBar: AppBar(
        backgroundColor: WerColors.charcoal,
        elevation: 0,
        title: Text('Storage & Cache',
            style: werHeader(fontSize: 18, color: WerColors.warmWhite)),
        iconTheme: const IconThemeData(color: WerColors.warmWhite),
      ),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.06),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: WerColors.gold.withOpacity(0.25)),
            ),
            child: Column(children: [
              Text('Cache size', style: werBody(color: _sub, fontSize: 13)),
              const SizedBox(height: 8),
              _loading
                  ? const SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(
                          color: WerColors.gold, strokeWidth: 2))
                  : Text(_fmt(_bytes),
                      style: werHeader(fontSize: 30, color: WerColors.gold)),
              const SizedBox(height: 8),
              Text(
                  'Temporary images and files. Clearing is safe. Your account, songs and Roots are not touched.',
                  textAlign: TextAlign.center,
                  style: werBody(color: _sub, fontSize: 12)),
            ]),
          ),
          const SizedBox(height: 20),
          GestureDetector(
            onTap: _clearing ? null : _clear,
            child: Container(
              width: double.infinity,
              height: 50,
              decoration: goldButtonDecoration(radius: 30),
              child: Center(
                child: _clearing
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                            color: Colors.black, strokeWidth: 2))
                    : Text('Clear Cache',
                        style: werBody(
                            color: Colors.black,
                            fontWeight: FontWeight.w700,
                            fontSize: 15)),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// PRIVACY POLICY (draft: have it reviewed before public launch)
// ─────────────────────────────────────────────────────────────
class _PrivacyPolicyScreen extends StatelessWidget {
  const _PrivacyPolicyScreen();

  static const String _text = '''WER PRIVACY POLICY

1. WHAT WE COLLECT
Account details (email, name, username, photo, bio), content you upload (songs, covers, lyrics), your activity in the app (plays, follows, likes, comments, Roots transactions), and basic device information needed to run the app.

2. HOW WE USE IT
To run your account, stream and deliver music, personalise recommendations, process Roots, keep WER safe from abuse and fraud, and improve the app.

3. WHO SEES WHAT
Your name, username, photo, bio and uploaded music are public. Your email and private details are not shown to other users.

4. SERVICES WE USE
WER relies on trusted providers to operate, including Firebase (sign-in), Supabase (database) and Cloudflare (file storage and delivery). They process data only to provide these services.

5. WE DO NOT SELL YOUR DATA
We do not sell your personal information to third parties.

6. YOUR CHOICES
You can edit your profile, clear your cache, and log out at any time. You can ask us to delete your account and data by emailing us.

7. SECURITY
We take reasonable steps to protect your data, but no system is completely secure.

8. CHANGES
We may update this policy. Continued use of WER means you accept the updated version.

9. CONTACT
jostarsociety@gmail.com''';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: WerColors.charcoal,
      appBar: AppBar(
        backgroundColor: WerColors.charcoal,
        elevation: 0,
        title: Text('Privacy Policy',
            style: werHeader(fontSize: 18, color: WerColors.warmWhite)),
        iconTheme: const IconThemeData(color: WerColors.warmWhite),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
        child: Text(_text,
            style: werBody(color: WerColors.warmWhite, fontSize: 13)
                .copyWith(height: 1.7)),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// BLOCKED ARTISTS
// ─────────────────────────────────────────────────────────────
class _BlockedArtistsScreen extends StatefulWidget {
  const _BlockedArtistsScreen();
  @override
  State<_BlockedArtistsScreen> createState() => _BlockedArtistsScreenState();
}

class _BlockedArtistsScreenState extends State<_BlockedArtistsScreen> {
  final _searchCtrl = TextEditingController();
  List<Map<String, dynamic>> _blocked = [];
  List<Map<String, dynamic>> _muted = [];
  List<Map<String, dynamic>> _results = [];
  bool _loading = true;
  bool _searching = false;

  @override
  void initState() {
    super.initState();
    _loadBlocked();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadBlocked() async {
    final list = await BlockService.getBlockedArtists();
    await MuteService.load();
    var muted = <Map<String, dynamic>>[];
    final ids = MuteService.mutedIds.toList();
    if (ids.isNotEmpty) {
      try {
        final res = await Supabase.instance.client
            .from('users')
            .select()
            .inFilter('id', ids);
        muted = List<Map<String, dynamic>>.from(res as List);
      } catch (_) {}
    }
    if (mounted) {
      setState(() {
        _blocked = list;
        _muted = muted;
        _loading = false;
      });
    }
  }

  Future<void> _unmute(Map<String, dynamic> a) async {
    HapticFeedback.lightImpact();
    try {
      await MuteService.unmute(a['id'] as String);
      songsChanged.value++;
      await _loadBlocked();
      _snack('${a['display_name'] ?? 'Artist'} unmuted');
    } catch (e) {
      _snack('Could not unmute: $e');
    }
  }

  Future<void> _search(String q) async {
    if (q.trim().isEmpty) {
      setState(() => _results = []);
      return;
    }
    setState(() => _searching = true);
    final res = await UserService.searchUsers(q.trim());
    final me = FirebaseAuth.instance.currentUser?.uid;
    if (!mounted) return;
    setState(() {
      _results = res
          .where((u) =>
              u['is_artist'] == true &&
              u['id'] != me &&
              !BlockService.blockedIds.contains(u['id']))
          .toList();
      _searching = false;
    });
  }

  void _snack(String msg) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(msg),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ));

  Future<void> _block(Map<String, dynamic> a) async {
    HapticFeedback.mediumImpact();
    await BlockService.block(a['id'] as String);
    _searchCtrl.clear();
    setState(() => _results = []);
    await _loadBlocked();
    _snack('${a['display_name'] ?? 'Artist'} blocked');
  }

  Future<void> _unblock(Map<String, dynamic> a) async {
    HapticFeedback.lightImpact();
    await BlockService.unblock(a['id'] as String);
    await _loadBlocked();
    _snack('${a['display_name'] ?? 'Artist'} unblocked');
  }

  Widget _tile(Map<String, dynamic> a, String label, VoidCallback onTap,
      {bool danger = false}) {
    final name = (a['display_name'] as String?) ?? 'Artist';
    final photo = a['photo_url'] as String?;
    final color = danger ? _errRed : WerColors.gold;
    return ListTile(
      leading: Container(
        width: 46,
        height: 46,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient:
              const LinearGradient(colors: [WerColors.goldLight, WerColors.purple]),
          image: photo != null
              ? DecorationImage(image: NetworkImage(photo), fit: BoxFit.cover)
              : null,
        ),
        child: photo == null
            ? Center(
                child: Text(name.isNotEmpty ? name[0].toUpperCase() : 'W',
                    style: werBody(
                        color: Colors.black,
                        fontWeight: FontWeight.w800,
                        fontSize: 16)))
            : null,
      ),
      title: Text(name,
          style: werBody(color: WerColors.warmWhite, fontWeight: FontWeight.w600)),
      subtitle: Text('Artist', style: werBody(color: _sub, fontSize: 12)),
      trailing: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            color: color.withOpacity(0.1),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: color.withOpacity(0.5)),
          ),
          child: Text(label,
              style: werBody(
                  color: color, fontSize: 12, fontWeight: FontWeight.w700)),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final searchingMode = _searchCtrl.text.trim().isNotEmpty;

    Widget body;
    if (searchingMode) {
      body = _searching
          ? const Center(
              child: CircularProgressIndicator(
                  color: WerColors.gold, strokeWidth: 2))
          : _results.isEmpty
              ? Center(
                  child: Text('No artists found', style: werBody(color: _sub)))
              : ListView(
                  children: _results
                      .map((a) =>
                          _tile(a, 'Block', () => _block(a), danger: true))
                      .toList());
    } else if (_loading) {
      body = const Center(
          child: CircularProgressIndicator(color: WerColors.gold, strokeWidth: 2));
    } else if (_blocked.isEmpty && _muted.isEmpty) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
              "You haven't blocked or muted any artists.\nSearch above to block one, or mute one from their profile.",
              textAlign: TextAlign.center,
              style: werBody(color: _sub, fontSize: 13)),
        ),
      );
    } else {
      body = ListView(children: [
        if (_blocked.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
            child: Text('Blocked (${_blocked.length})',
                style: werBody(
                    color: _sub, fontSize: 12, fontWeight: FontWeight.w600)),
          ),
          ..._blocked.map((a) => _tile(a, 'Unblock', () => _unblock(a))),
        ],
        if (_muted.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
            child: Text('Muted (${_muted.length})',
                style: werBody(
                    color: _sub, fontSize: 12, fontWeight: FontWeight.w600)),
          ),
          ..._muted.map((a) => _tile(a, 'Unmute', () => _unmute(a))),
        ],
      ]);
    }

    return Scaffold(
      backgroundColor: WerColors.charcoal,
      appBar: AppBar(
        backgroundColor: WerColors.charcoal,
        elevation: 0,
        title: Text('Blocked and muted artists',
            style: werHeader(fontSize: 18, color: WerColors.warmWhite)),
        iconTheme: const IconThemeData(color: WerColors.warmWhite),
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: TextField(
            controller: _searchCtrl,
            onChanged: _search,
            style: werBody(color: WerColors.warmWhite),
            cursorColor: WerColors.gold,
            decoration: InputDecoration(
              hintText: 'Search an artist to block...',
              hintStyle: werBody(color: _sub),
              prefixIcon: const Icon(Icons.search_rounded, color: WerColors.gold),
              filled: true,
              fillColor: Colors.white.withOpacity(0.07),
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide.none),
              focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide(color: WerColors.gold.withOpacity(0.5))),
            ),
          ),
        ),
        Expanded(child: body),
      ]),
    );
  }
}