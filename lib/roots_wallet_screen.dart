import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dart:ui';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:timeago/timeago.dart' as timeago;
import 'theme.dart';

// ─────────────────────────────────────────────────────────────
//  ROOTS WALLET SERVICE — clean layer, easy Supabase migration
// ─────────────────────────────────────────────────────────────
class RootsWalletService {
  static final _db = FirebaseFirestore.instance;

  static Stream<DocumentSnapshot> streamWallet(String userId) {
    return _db.collection('wallets').doc(userId).snapshots();
  }

  static Stream<QuerySnapshot> streamTransactions(String userId) {
    return _db
        .collection('transactions')
        .where('userId', isEqualTo: userId)
        .orderBy('timestamp', descending: true)
        .limit(30)
        .snapshots();
  }

  static Future<void> requestTopUp({
    required String userId,
    required int amount,
    required String phone,
    required String method, // 'mtn' or 'airtel'
  }) async {
    await _db.collection('topup_requests').add({
      'userId': userId,
      'amount': amount,
      'phone': phone,
      'method': method,
      'status': 'pending',
      'ugxAmount': amount * 100, // 1 Root = 100 UGX
      'timestamp': FieldValue.serverTimestamp(),
    });
  }

  static Future<void> requestWithdrawal({
    required String userId,
    required int roots,
    required String phone,
    required String method,
  }) async {
    await _db.collection('withdrawal_requests').add({
      'userId': userId,
      'roots': roots,
      'ugxAmount': roots * 85, // 1 Root = 85 UGX after 15% WER fee
      'phone': phone,
      'method': method,
      'status': 'pending',
      'timestamp': FieldValue.serverTimestamp(),
    });
  }

  static Future<void> sendRoots({
    required String fromUserId,
    required String toUserId,
    required String toDisplayName,
    required int amount,
  }) async {
    final batch = _db.batch();

    // Deduct from sender
    batch.update(_db.collection('wallets').doc(fromUserId), {
      'balance': FieldValue.increment(-amount),
      'totalSpent': FieldValue.increment(amount),
      'updatedAt': FieldValue.serverTimestamp(),
    });

    // Add to receiver
    batch.update(_db.collection('wallets').doc(toUserId), {
      'balance': FieldValue.increment(amount),
      'totalEarned': FieldValue.increment(amount),
      'updatedAt': FieldValue.serverTimestamp(),
    });

    // Record transaction for sender
    batch.set(_db.collection('transactions').doc(), {
      'userId': fromUserId,
      'type': 'sent',
      'amount': -amount,
      'description': 'Sent to $toDisplayName',
      'timestamp': FieldValue.serverTimestamp(),
    });

    // Record transaction for receiver
    batch.set(_db.collection('transactions').doc(), {
      'userId': toUserId,
      'type': 'received',
      'amount': amount,
      'description': 'Received from you',
      'timestamp': FieldValue.serverTimestamp(),
    });

    await batch.commit();
  }
}

// ─────────────────────────────────────────────────────────────
//  ROOTS WALLET SCREEN
// ─────────────────────────────────────────────────────────────
class RootsWalletScreen extends StatefulWidget {
  final bool isArtist;
  const RootsWalletScreen({super.key, required this.isArtist});

  @override
  State<RootsWalletScreen> createState() => _RootsWalletScreenState();
}

class _RootsWalletScreenState extends State<RootsWalletScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final user = FirebaseAuth.instance.currentUser;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
        length: widget.isArtist ? 3 : 2, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF0D0118) : Colors.white,
      body: SafeArea(
        child: Column(
          children: [
            // ── Header ────────────────────────────────────────
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
              child: Row(
                children: [
                  GestureDetector(
                    onTap: () => Navigator.pop(context),
                    child: Container(
                      width: 38, height: 38,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white.withOpacity(isDark ? 0.08 : 0.6),
                        border: Border.all(
                            color: Colors.white.withOpacity(isDark ? 0.12 : 0.4)),
                      ),
                      child: Icon(Icons.arrow_back_ios_rounded,
                          size: 16,
                          color: isDark ? Colors.white : Colors.black87),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Text('🪙 Roots Wallet',
                      style: GoogleFonts.manrope(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: WerColors.gold)),
                ],
              ),
            ),

            // ── Balance card ──────────────────────────────────
            if (user != null)
              StreamBuilder<DocumentSnapshot>(
                stream: RootsWalletService.streamWallet(user!.uid),
                builder: (context, snap) {
                  final data = snap.data?.data() as Map<String, dynamic>?;
                  final balance = data?['balance'] ?? 0;
                  final totalEarned = data?['totalEarned'] ?? 0;
                  final totalSpent = data?['totalSpent'] ?? 0;
                  return _BalanceCard(
                    balance: balance,
                    totalEarned: totalEarned,
                    totalSpent: totalSpent,
                    isDark: isDark,
                    isArtist: widget.isArtist,
                  );
                },
              ),

            // ── Tab bar ───────────────────────────────────────
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(30),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 15, sigmaY: 15),
                  child: Container(
                    decoration: BoxDecoration(
                      color: isDark
                          ? Colors.white.withOpacity(0.06)
                          : Colors.white.withOpacity(0.6),
                      borderRadius: BorderRadius.circular(30),
                      border: Border.all(
                          color: Colors.white
                              .withOpacity(isDark ? 0.1 : 0.5)),
                    ),
                    child: TabBar(
                      controller: _tabController,
                      indicator: BoxDecoration(
                        gradient: const LinearGradient(
                            colors: [WerColors.goldLight, WerColors.gold]),
                        borderRadius: BorderRadius.circular(30),
                        boxShadow: [
                          BoxShadow(
                              color: WerColors.goldGlow, blurRadius: 12)
                        ],
                      ),
                      labelColor: Colors.black,
                      unselectedLabelColor: isDark
                          ? WerColors.darkTextSub
                          : Colors.black54,
                      dividerColor: Colors.transparent,
                      labelStyle: const TextStyle(
                          fontWeight: FontWeight.w700, fontSize: 12),
                      tabs: [
                        const Tab(text: '📋 History'),
                        const Tab(text: '➕ Top Up'),
                        if (widget.isArtist)
                          const Tab(text: '💸 Withdraw'),
                      ],
                    ),
                  ),
                ),
              ),
            ),

            const SizedBox(height: 8),

            Expanded(
              child: TabBarView(
                controller: _tabController,
                children: [
                  _TransactionHistoryTab(isDark: isDark),
                  _TopUpTab(isDark: isDark),
                  if (widget.isArtist) _WithdrawTab(isDark: isDark),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  BALANCE CARD
// ─────────────────────────────────────────────────────────────
class _BalanceCard extends StatelessWidget {
  final int balance, totalEarned, totalSpent;
  final bool isDark, isArtist;

  const _BalanceCard({
    required this.balance,
    required this.totalEarned,
    required this.totalSpent,
    required this.isDark,
    required this.isArtist,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
          child: Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: isDark
                    ? [
                        WerColors.purple.withOpacity(0.5),
                        WerColors.gold.withOpacity(0.2),
                      ]
                    : [
                        WerColors.purple.withOpacity(0.2),
                        WerColors.gold.withOpacity(0.1),
                      ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                  color: WerColors.gold.withOpacity(0.4)),
            ),
            child: Column(
              children: [
                // Balance
                Text('YOUR BALANCE',
                    style: TextStyle(
                        color: isDark ? Colors.white54 : Colors.black45,
                        fontSize: 11,
                        letterSpacing: 1.5,
                        fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    const Text('🪙', style: TextStyle(fontSize: 32)),
                    const SizedBox(width: 8),
                    Text('$balance',
                        style: GoogleFonts.manrope(
                            fontSize: 52,
                            fontWeight: FontWeight.w800,
                            color: WerColors.gold)),
                    const SizedBox(width: 6),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text('ROOTS',
                          style: TextStyle(
                              color: isDark
                                  ? Colors.white54
                                  : Colors.black45,
                              fontSize: 13,
                              fontWeight: FontWeight.w600)),
                    ),
                  ],
                ),
                Text('≈ ${(balance * 100).toString()} UGX',
                    style: TextStyle(
                        color: isDark ? Colors.white38 : Colors.black38,
                        fontSize: 12)),
                const SizedBox(height: 20),

                // Stats row
                Row(
                  children: [
                    Expanded(
                      child: _statChip(
                          '⬇️ Received',
                          '$totalEarned Roots',
                          WerColors.green,
                          isDark),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _statChip(
                          '⬆️ Spent',
                          '$totalSpent Roots',
                          Colors.orange,
                          isDark),
                    ),
                  ],
                ),

                // Send Roots button
                const SizedBox(height: 14),
                GestureDetector(
                  onTap: () => _showSendRootsSheet(context),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(isDark ? 0.08 : 0.5),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                          color: WerColors.gold.withOpacity(0.3)),
                    ),
                    child: const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.send_rounded,
                            color: WerColors.gold, size: 16),
                        SizedBox(width: 8),
                        Text('Send Roots',
                            style: TextStyle(
                                color: WerColors.gold,
                                fontWeight: FontWeight.w600)),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _statChip(
      String label, String value, Color color, bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
      decoration: BoxDecoration(
        color: color.withOpacity(0.1),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withOpacity(0.3)),
      ),
      child: Column(
        children: [
          Text(label,
              style: TextStyle(
                  color: isDark ? Colors.white54 : Colors.black45,
                  fontSize: 10)),
          const SizedBox(height: 4),
          Text(value,
              style: TextStyle(
                  color: color,
                  fontWeight: FontWeight.bold,
                  fontSize: 13)),
        ],
      ),
    );
  }

  void _showSendRootsSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _SendRootsSheet(isDark: isDark),
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  TRANSACTION HISTORY TAB
// ─────────────────────────────────────────────────────────────
class _TransactionHistoryTab extends StatelessWidget {
  final bool isDark;
  const _TransactionHistoryTab({required this.isDark});

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return const SizedBox.shrink();

    return StreamBuilder<QuerySnapshot>(
      stream: RootsWalletService.streamTransactions(user.uid),
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return _loadingShimmer(isDark);
        }
        if (!snap.hasData || snap.data!.docs.isEmpty) {
          return _emptyState(isDark);
        }

        return ListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
          itemCount: snap.data!.docs.length,
          itemBuilder: (_, i) {
            final tx =
                snap.data!.docs[i].data() as Map<String, dynamic>;
            return _TransactionTile(tx: tx, isDark: isDark);
          },
        );
      },
    );
  }

  Widget _emptyState(bool isDark) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Text('🪙', style: TextStyle(fontSize: 56)),
          const SizedBox(height: 12),
          Text('No transactions yet',
              style: TextStyle(
                  color: isDark ? Colors.white70 : Colors.black54,
                  fontWeight: FontWeight.bold,
                  fontSize: 16)),
          Text('Top up your wallet to get started!',
              style: TextStyle(
                  color: isDark
                      ? WerColors.darkTextSub
                      : Colors.black38,
                  fontSize: 13)),
        ],
      ),
    );
  }

  Widget _loadingShimmer(bool isDark) {
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
      itemCount: 6,
      itemBuilder: (_, __) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        height: 68,
        decoration: BoxDecoration(
          color: isDark
              ? Colors.white.withOpacity(0.05)
              : Colors.black.withOpacity(0.04),
          borderRadius: BorderRadius.circular(16),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  TRANSACTION TILE
// ─────────────────────────────────────────────────────────────
class _TransactionTile extends StatelessWidget {
  final Map<String, dynamic> tx;
  final bool isDark;
  const _TransactionTile({required this.tx, required this.isDark});

  @override
  Widget build(BuildContext context) {
    final type = tx['type'] ?? 'general';
    final amount = tx['amount'] ?? 0;
    final isPositive = amount > 0;
    final timestamp = tx['timestamp'] as Timestamp?;

    final Map<String, dynamic> typeInfo = {
      'received': {'icon': '⬇️', 'color': WerColors.green},
      'sent': {'icon': '⬆️', 'color': Colors.orange},
      'topup': {'icon': '➕', 'color': WerColors.gold},
      'withdrawal': {'icon': '💸', 'color': Colors.red},
      'stream': {'icon': '🎵', 'color': WerColors.purple},
    };

    final info = typeInfo[type] ?? {'icon': '🪙', 'color': WerColors.gold};
    final Color color = info['color'];

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withOpacity(0.05)
            : Colors.white.withOpacity(0.85),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
            color: Colors.white.withOpacity(isDark ? 0.08 : 0.4)),
      ),
      child: Row(
        children: [
          Container(
            width: 44, height: 44,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color.withOpacity(0.15),
              border: Border.all(color: color.withOpacity(0.4)),
            ),
            child: Center(
                child: Text(info['icon'],
                    style: const TextStyle(fontSize: 20))),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tx['description'] ?? 'Transaction',
                    style: TextStyle(
                        color: isDark ? Colors.white : Colors.black87,
                        fontWeight: FontWeight.w600,
                        fontSize: 14)),
                if (timestamp != null)
                  Text(timeago.format(timestamp.toDate()),
                      style: TextStyle(
                          color: isDark
                              ? WerColors.darkTextSub
                              : Colors.black45,
                          fontSize: 11)),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '${isPositive ? '+' : ''}$amount 🪙',
                style: TextStyle(
                    color: isPositive ? WerColors.green : Colors.orange,
                    fontWeight: FontWeight.bold,
                    fontSize: 15),
              ),
              Text(
                '${(amount.abs() * 100)} UGX',
                style: TextStyle(
                    color: isDark ? Colors.white38 : Colors.black38,
                    fontSize: 10),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  TOP UP TAB
// ─────────────────────────────────────────────────────────────
class _TopUpTab extends StatefulWidget {
  final bool isDark;
  const _TopUpTab({required this.isDark});

  @override
  State<_TopUpTab> createState() => _TopUpTabState();
}

class _TopUpTabState extends State<_TopUpTab> {
  final _phoneCtrl = TextEditingController();
  String _method = 'mtn';
  int _selectedAmount = 500;
  bool _loading = false;
  final user = FirebaseAuth.instance.currentUser;

  final List<Map<String, dynamic>> _packages = [
    {'roots': 5, 'ugx': 500, 'label': 'Starter'},
    {'roots': 15, 'ugx': 1500, 'label': 'Popular'},
    {'roots': 35, 'ugx': 3500, 'label': 'Value'},
    {'roots': 100, 'ugx': 10000, 'label': 'Premium'},
  ];

  Future<void> _topUp() async {
    if (_phoneCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Enter your phone number'),
          backgroundColor: Colors.red));
      return;
    }
    setState(() => _loading = true);
    try {
      await RootsWalletService.requestTopUp(
        userId: user!.uid,
        amount: _selectedAmount,
        phone: _phoneCtrl.text.trim(),
        method: _method,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
              '✅ Top up request sent! Check your $_method for payment prompt.'),
          backgroundColor: WerColors.purple,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12)),
        ));
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Failed: $e'),
          backgroundColor: Colors.red));
    } finally {
      setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDark;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Packages
          Text('Choose Package',
              style: TextStyle(
                  color: isDark ? Colors.white70 : Colors.black54,
                  fontWeight: FontWeight.w600,
                  fontSize: 13)),
          const SizedBox(height: 10),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisSpacing: 10,
            mainAxisSpacing: 10,
            childAspectRatio: 1.6,
            children: _packages.map((pkg) {
              final isSelected = _selectedAmount == pkg['roots'];
              return GestureDetector(
                onTap: () =>
                    setState(() => _selectedAmount = pkg['roots']),
                child: Container(
                  decoration: BoxDecoration(
                    gradient: isSelected
                        ? const LinearGradient(colors: [
                            WerColors.goldLight,
                            WerColors.gold
                          ])
                        : null,
                    color: isSelected
                        ? null
                        : (isDark
                            ? Colors.white.withOpacity(0.05)
                            : Colors.white.withOpacity(0.7)),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                        color: isSelected
                            ? WerColors.gold
                            : Colors.white
                                .withOpacity(isDark ? 0.1 : 0.4)),
                    boxShadow: isSelected
                        ? [
                            BoxShadow(
                                color: WerColors.goldGlow,
                                blurRadius: 12)
                          ]
                        : [],
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text('🪙 ${pkg['roots']}',
                          style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: isSelected
                                  ? Colors.black
                                  : WerColors.gold)),
                      Text('Roots',
                          style: TextStyle(
                              fontSize: 11,
                              color: isSelected
                                  ? Colors.black54
                                  : (isDark
                                      ? Colors.white54
                                      : Colors.black45))),
                      Text('${pkg['ugx']} UGX',
                          style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: isSelected
                                  ? Colors.black87
                                  : (isDark
                                      ? Colors.white70
                                      : Colors.black54))),
                      Container(
                        margin: const EdgeInsets.only(top: 4),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? Colors.black.withOpacity(0.1)
                              : WerColors.gold.withOpacity(0.1),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(pkg['label'],
                            style: TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.w700,
                                color: isSelected
                                    ? Colors.black
                                    : WerColors.gold)),
                      ),
                    ],
                  ),
                ),
              );
            }).toList(),
          ),

          const SizedBox(height: 20),

          // Payment method
          Text('Payment Method',
              style: TextStyle(
                  color: isDark ? Colors.white70 : Colors.black54,
                  fontWeight: FontWeight.w600,
                  fontSize: 13)),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _methodCard(
                    'mtn', '📱 MTN MoMo', const Color(0xFFFFCC00), isDark),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _methodCard('airtel', '📱 Airtel Money',
                    const Color(0xFFFF0000), isDark),
              ),
            ],
          ),

          const SizedBox(height: 20),

          // Phone number
          Text('Phone Number',
              style: TextStyle(
                  color: isDark ? Colors.white70 : Colors.black54,
                  fontWeight: FontWeight.w600,
                  fontSize: 13)),
          const SizedBox(height: 8),
          TextField(
            controller: _phoneCtrl,
            keyboardType: TextInputType.phone,
            style: TextStyle(
                color: isDark ? Colors.white : Colors.black87),
            decoration: InputDecoration(
              hintText: '07XXXXXXXX',
              hintStyle: TextStyle(
                  color: isDark ? Colors.white38 : Colors.black38),
              prefixText: '+256 ',
              prefixStyle: TextStyle(
                  color: WerColors.gold, fontWeight: FontWeight.bold),
              filled: true,
              fillColor: isDark
                  ? Colors.white.withOpacity(0.06)
                  : Colors.black.withOpacity(0.04),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide.none,
              ),
            ),
          ),

          const SizedBox(height: 20),

          // Summary
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: WerColors.gold.withOpacity(0.08),
              borderRadius: BorderRadius.circular(16),
              border:
                  Border.all(color: WerColors.gold.withOpacity(0.3)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('You will receive:',
                    style: TextStyle(
                        color:
                            isDark ? Colors.white54 : Colors.black45)),
                Text('🪙 $_selectedAmount Roots',
                    style: const TextStyle(
                        color: WerColors.gold,
                        fontWeight: FontWeight.bold,
                        fontSize: 16)),
              ],
            ),
          ),

          const SizedBox(height: 16),

          // Top up button
          GestureDetector(
            onTap: _loading ? null : _topUp,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 16),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                    colors: [WerColors.goldLight, WerColors.gold]),
                borderRadius: BorderRadius.circular(20),
                boxShadow: [
                  BoxShadow(
                      color: WerColors.goldGlow, blurRadius: 16)
                ],
              ),
              child: Center(
                child: _loading
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.black))
                    : Text(
                        'Top Up with ${_method == 'mtn' ? 'MTN MoMo' : 'Airtel Money'}',
                        style: const TextStyle(
                            color: Colors.black,
                            fontWeight: FontWeight.bold,
                            fontSize: 15)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _methodCard(
      String method, String label, Color color, bool isDark) {
    final isSelected = _method == method;
    return GestureDetector(
      onTap: () => setState(() => _method = method),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          color: isSelected
              ? color.withOpacity(0.15)
              : (isDark
                  ? Colors.white.withOpacity(0.05)
                  : Colors.white.withOpacity(0.7)),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
              color: isSelected
                  ? color.withOpacity(0.6)
                  : Colors.white.withOpacity(isDark ? 0.1 : 0.4),
              width: isSelected ? 2 : 1),
        ),
        child: Center(
          child: Text(label,
              style: TextStyle(
                  color: isSelected
                      ? color
                      : (isDark ? Colors.white54 : Colors.black45),
                  fontWeight: FontWeight.w600,
                  fontSize: 12)),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  WITHDRAW TAB (artists only)
// ─────────────────────────────────────────────────────────────
class _WithdrawTab extends StatefulWidget {
  final bool isDark;
  const _WithdrawTab({required this.isDark});

  @override
  State<_WithdrawTab> createState() => _WithdrawTabState();
}

class _WithdrawTabState extends State<_WithdrawTab> {
  final _phoneCtrl = TextEditingController();
  final _amountCtrl = TextEditingController();
  String _method = 'mtn';
  bool _loading = false;
  final user = FirebaseAuth.instance.currentUser;

  Future<void> _withdraw() async {
    final roots = int.tryParse(_amountCtrl.text.trim()) ?? 0;
    if (roots < 10) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Minimum withdrawal is 10 Roots'),
          backgroundColor: Colors.red));
      return;
    }
    if (_phoneCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Enter your phone number'),
          backgroundColor: Colors.red));
      return;
    }
    setState(() => _loading = true);
    try {
      await RootsWalletService.requestWithdrawal(
        userId: user!.uid,
        roots: roots,
        phone: _phoneCtrl.text.trim(),
        method: _method,
      );
      _amountCtrl.clear();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
              '✅ Withdrawal request sent! You will receive ${roots * 85} UGX within 24 hours.'),
          backgroundColor: WerColors.purple,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12)),
        ));
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Failed: $e'),
          backgroundColor: Colors.red));
    } finally {
      setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDark;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Info banner
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: WerColors.purple.withOpacity(0.1),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                  color: WerColors.purple.withOpacity(0.3)),
            ),
            child: Row(
              children: [
                const Text('ℹ️', style: TextStyle(fontSize: 20)),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'WER takes 15% platform fee. Minimum withdrawal is 10 Roots (≈ 850 UGX).',
                    style: TextStyle(
                        color:
                            isDark ? Colors.white60 : Colors.black54,
                        fontSize: 12,
                        height: 1.4),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 20),

          // Amount
          Text('Roots to Withdraw',
              style: TextStyle(
                  color: isDark ? Colors.white70 : Colors.black54,
                  fontWeight: FontWeight.w600,
                  fontSize: 13)),
          const SizedBox(height: 8),
          TextField(
            controller: _amountCtrl,
            keyboardType: TextInputType.number,
            style: TextStyle(
                color: isDark ? Colors.white : Colors.black87),
            onChanged: (val) => setState(() {}),
            decoration: InputDecoration(
              hintText: 'Min 10 Roots',
              hintStyle: TextStyle(
                  color: isDark ? Colors.white38 : Colors.black38),
              prefixText: '🪙 ',
              filled: true,
              fillColor: isDark
                  ? Colors.white.withOpacity(0.06)
                  : Colors.black.withOpacity(0.04),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide.none,
              ),
            ),
          ),

          // UGX equivalent
          if (_amountCtrl.text.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              'You will receive: ${(int.tryParse(_amountCtrl.text) ?? 0) * 85} UGX (after 15% fee)',
              style: const TextStyle(
                  color: WerColors.green,
                  fontSize: 13,
                  fontWeight: FontWeight.w600),
            ),
          ],

          const SizedBox(height: 20),

          // Payment method
          Text('Send to',
              style: TextStyle(
                  color: isDark ? Colors.white70 : Colors.black54,
                  fontWeight: FontWeight.w600,
                  fontSize: 13)),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: GestureDetector(
                  onTap: () => setState(() => _method = 'mtn'),
                  child: _methodCard('mtn', '📱 MTN MoMo',
                      const Color(0xFFFFCC00), isDark),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: GestureDetector(
                  onTap: () => setState(() => _method = 'airtel'),
                  child: _methodCard('airtel', '📱 Airtel Money',
                      const Color(0xFFFF0000), isDark),
                ),
              ),
            ],
          ),

          const SizedBox(height: 20),

          // Phone number
          Text('Phone Number',
              style: TextStyle(
                  color: isDark ? Colors.white70 : Colors.black54,
                  fontWeight: FontWeight.w600,
                  fontSize: 13)),
          const SizedBox(height: 8),
          TextField(
            controller: _phoneCtrl,
            keyboardType: TextInputType.phone,
            style: TextStyle(
                color: isDark ? Colors.white : Colors.black87),
            decoration: InputDecoration(
              hintText: '07XXXXXXXX',
              hintStyle: TextStyle(
                  color: isDark ? Colors.white38 : Colors.black38),
              prefixText: '+256 ',
              prefixStyle: const TextStyle(
                  color: WerColors.gold, fontWeight: FontWeight.bold),
              filled: true,
              fillColor: isDark
                  ? Colors.white.withOpacity(0.06)
                  : Colors.black.withOpacity(0.04),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide.none,
              ),
            ),
          ),

          const SizedBox(height: 20),

          // Withdraw button
          GestureDetector(
            onTap: _loading ? null : _withdraw,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 16),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                    colors: [WerColors.goldLight, WerColors.gold]),
                borderRadius: BorderRadius.circular(20),
                boxShadow: [
                  BoxShadow(
                      color: WerColors.goldGlow, blurRadius: 16)
                ],
              ),
              child: Center(
                child: _loading
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.black))
                    : const Text('Request Withdrawal',
                        style: TextStyle(
                            color: Colors.black,
                            fontWeight: FontWeight.bold,
                            fontSize: 15)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _methodCard(
      String method, String label, Color color, bool isDark) {
    final isSelected = _method == method;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(
        color: isSelected
            ? color.withOpacity(0.15)
            : (isDark
                ? Colors.white.withOpacity(0.05)
                : Colors.white.withOpacity(0.7)),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
            color: isSelected
                ? color.withOpacity(0.6)
                : Colors.white.withOpacity(isDark ? 0.1 : 0.4),
            width: isSelected ? 2 : 1),
      ),
      child: Center(
        child: Text(label,
            style: TextStyle(
                color: isSelected
                    ? color
                    : (isDark ? Colors.white54 : Colors.black45),
                fontWeight: FontWeight.w600,
                fontSize: 12)),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  SEND ROOTS SHEET
// ─────────────────────────────────────────────────────────────
class _SendRootsSheet extends StatefulWidget {
  final bool isDark;
  const _SendRootsSheet({required this.isDark});

  @override
  State<_SendRootsSheet> createState() => _SendRootsSheetState();
}

class _SendRootsSheetState extends State<_SendRootsSheet> {
  final _searchCtrl = TextEditingController();
  final _amountCtrl = TextEditingController();
  Map<String, dynamic>? _selectedUser;
  List<Map<String, dynamic>> _results = [];
  bool _loading = false;
  bool _sending = false;
  final user = FirebaseAuth.instance.currentUser;

  Future<void> _search(String query) async {
    if (query.trim().isEmpty) {
      setState(() => _results = []);
      return;
    }
    setState(() => _loading = true);
    final snap = await FirebaseFirestore.instance
        .collection('users')
        .where('displayName', isGreaterThanOrEqualTo: query)
        .where('displayName', isLessThanOrEqualTo: '$query\uf8ff')
        .limit(8)
        .get();
    setState(() {
      _results = snap.docs
          .where((d) => d.id != user?.uid)
          .map((d) => {'id': d.id, ...d.data()})
          .toList();
      _loading = false;
    });
  }

  Future<void> _send() async {
    if (_selectedUser == null) return;
    final amount = int.tryParse(_amountCtrl.text.trim()) ?? 0;
    if (amount <= 0) return;
    setState(() => _sending = true);
    try {
      await RootsWalletService.sendRoots(
        fromUserId: user!.uid,
        toUserId: _selectedUser!['id'],
        toDisplayName: _selectedUser!['displayName'] ?? 'User',
        amount: amount,
      );
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
              '✅ Sent $amount Roots to ${_selectedUser!['displayName']}!'),
          backgroundColor: WerColors.purple,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12)),
        ));
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Failed: $e'),
          backgroundColor: Colors.red));
    } finally {
      setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDark;
    return Container(
      height: MediaQuery.of(context).size.height * 0.75,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1A0A2E) : Colors.white,
        borderRadius:
            const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: Column(
        children: [
          Container(
            margin: const EdgeInsets.only(top: 12),
            width: 40, height: 4,
            decoration: BoxDecoration(
                color: Colors.grey.withOpacity(0.3),
                borderRadius: BorderRadius.circular(2)),
          ),
          Padding(
            padding: const EdgeInsets.all(20),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('Send Roots',
                    style: GoogleFonts.manrope(
                        fontWeight: FontWeight.w700,
                        fontSize: 18,
                        color: WerColors.gold)),
                if (_selectedUser != null && _amountCtrl.text.isNotEmpty)
                  GestureDetector(
                    onTap: _sending ? null : _send,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 20, vertical: 8),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(colors: [
                          WerColors.goldLight,
                          WerColors.gold
                        ]),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: _sending
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.black))
                          : const Text('Send',
                              style: TextStyle(
                                  color: Colors.black,
                                  fontWeight: FontWeight.bold)),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(
                children: [
                  // Search user
                  TextField(
                    controller: _searchCtrl,
                    onChanged: _search,
                    style: TextStyle(
                        color: isDark ? Colors.white : Colors.black87),
                    decoration: InputDecoration(
                      hintText: 'Search user to send to...',
                      hintStyle: TextStyle(
                          color: isDark
                              ? Colors.white38
                              : Colors.black38),
                      prefixIcon: const Icon(Icons.search,
                          color: WerColors.gold),
                      filled: true,
                      fillColor: isDark
                          ? Colors.white.withOpacity(0.06)
                          : Colors.black.withOpacity(0.04),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),

                  // Search results
                  if (_loading)
                    const Padding(
                      padding: EdgeInsets.all(8),
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: WerColors.gold),
                    ),
                  ..._results.map((u) => ListTile(
                        leading: CircleAvatar(
                          backgroundColor: WerColors.purple.withOpacity(0.3),
                          backgroundImage: u['photoUrl'] != null
                              ? NetworkImage(u['photoUrl'])
                              : null,
                          child: u['photoUrl'] == null
                              ? Text(
                                  (u['displayName'] ?? 'U')[0]
                                      .toUpperCase(),
                                  style: const TextStyle(
                                      color: WerColors.gold))
                              : null,
                        ),
                        title: Text(u['displayName'] ?? 'User',
                            style: TextStyle(
                                color: isDark
                                    ? Colors.white
                                    : Colors.black87)),
                        trailing: _selectedUser?['id'] == u['id']
                            ? const Icon(Icons.check_circle,
                                color: WerColors.gold)
                            : null,
                        onTap: () => setState(() {
                          _selectedUser = u;
                          _results = [];
                          _searchCtrl.text =
                              u['displayName'] ?? '';
                        }),
                      )),

                  // Selected user + amount
                  if (_selectedUser != null) ...[
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: WerColors.gold.withOpacity(0.08),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                            color: WerColors.gold.withOpacity(0.3)),
                      ),
                      child: Row(
                        children: [
                          const Text('🪙',
                              style: TextStyle(fontSize: 20)),
                          const SizedBox(width: 10),
                          Text(
                              'Sending to ${_selectedUser!['displayName']}',
                              style: const TextStyle(
                                  color: WerColors.gold,
                                  fontWeight: FontWeight.w600)),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _amountCtrl,
                      keyboardType: TextInputType.number,
                      onChanged: (_) => setState(() {}),
                      style: TextStyle(
                          color: isDark ? Colors.white : Colors.black87),
                      decoration: InputDecoration(
                        hintText: 'Amount in Roots',
                        hintStyle: TextStyle(
                            color: isDark
                                ? Colors.white38
                                : Colors.black38),
                        prefixText: '🪙 ',
                        filled: true,
                        fillColor: isDark
                            ? Colors.white.withOpacity(0.06)
                            : Colors.black.withOpacity(0.04),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}