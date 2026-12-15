import 'package:flutter/material.dart';

void main() {
  runApp(const Track360App());
}

class Track360App extends StatelessWidget {
  const Track360App({super.key});

  @override
  Widget build(BuildContext context) {
    const brand = Color(0xFF155EEF);
    return MaterialApp(
      title: 'Track360',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: brand),
        scaffoldBackgroundColor: const Color(0xFFF6F8FC),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFFF6F8FC),
          surfaceTintColor: Colors.transparent,
          elevation: 0,
        ),
        cardTheme: CardThemeData(
          color: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: const BorderSide(color: Color(0xFFE8ECF4)),
          ),
        ),
      ),
      home: const MainShell(),
    );
  }
}

class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int selectedIndex = 0;

  static const pages = <Widget>[
    HomeScreen(),
    FeatureScreen(
      title: 'Live Tracking',
      subtitle: 'Start sharing your location when you are ready.',
      icon: Icons.my_location_rounded,
      details: ['Your current location', 'Consent-based people sharing', 'Live movement updates'],
    ),
    FeatureScreen(
      title: 'My Vehicles',
      subtitle: 'Manage vehicles and compatible GPS devices.',
      icon: Icons.directions_car_rounded,
      details: ['Add bike, car or truck', 'Pair a supported GPS tracker', 'View last known device status'],
    ),
    FeatureScreen(
      title: 'People',
      subtitle: 'Location sharing is always permission-based.',
      icon: Icons.people_alt_rounded,
      details: ['Send a location request', 'Accept or reject invitations', 'Stop sharing at any time'],
    ),
    FeatureScreen(
      title: 'Trip History',
      subtitle: 'Your route trail and previous journeys will appear here.',
      icon: Icons.route_rounded,
      details: ['Choose a date', 'Review distance and duration', 'Replay or delete a saved trip'],
    ),
    FeatureScreen(
      title: 'Alerts',
      subtitle: 'Stay informed about important tracking events.',
      icon: Icons.notifications_active_rounded,
      details: ['Geofence entry and exit', 'Overspeed alerts when supported', 'GPS device offline alerts'],
    ),
    FeatureScreen(
      title: 'Premium',
      subtitle: 'More vehicles, longer history and an ad-free experience.',
      icon: Icons.workspace_premium_rounded,
      details: ['Free plan with basic features', 'Premium plan planned', 'Business fleet plan planned'],
    ),
    FeatureScreen(
      title: 'Settings',
      subtitle: 'Manage your account, map and privacy controls.',
      icon: Icons.settings_rounded,
      details: ['Location permissions', 'Map provider preferences', 'Privacy and data controls'],
    ),
  ];

  static const labels = [
    'Home', 'Live Tracking', 'My Vehicles', 'People',
    'History', 'Alerts', 'Premium', 'Settings'
  ];

  static const icons = [
    Icons.home_rounded,
    Icons.my_location_rounded,
    Icons.directions_car_rounded,
    Icons.people_alt_rounded,
    Icons.route_rounded,
    Icons.notifications_active_rounded,
    Icons.workspace_premium_rounded,
    Icons.settings_rounded,
  ];

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 760;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 20,
        title: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primary,
                borderRadius: BorderRadius.circular(11),
              ),
              child: const Icon(Icons.near_me_rounded, color: Colors.white, size: 21),
            ),
            const SizedBox(width: 10),
            const Text('Track360', style: TextStyle(fontWeight: FontWeight.w800)),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Notifications',
            onPressed: () => setState(() => selectedIndex = 5),
            icon: const Icon(Icons.notifications_none_rounded),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Row(
        children: [
          if (wide)
            NavigationRail(
              selectedIndex: selectedIndex,
              onDestinationSelected: (value) => setState(() => selectedIndex = value),
              labelType: NavigationRailLabelType.all,
              destinations: List.generate(labels.length, (i) =>
                NavigationRailDestination(icon: Icon(icons[i]), label: Text(labels[i]))),
            ),
          Expanded(
            child: IndexedStack(index: selectedIndex, children: pages),
          ),
        ],
      ),
      bottomNavigationBar: wide ? null : NavigationBar(
        selectedIndex: selectedIndex > 4 ? 0 : selectedIndex,
        onDestinationSelected: (value) => setState(() => selectedIndex = value),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_rounded), label: 'Home'),
          NavigationDestination(icon: Icon(Icons.my_location_rounded), label: 'Track'),
          NavigationDestination(icon: Icon(Icons.directions_car_rounded), label: 'Vehicles'),
          NavigationDestination(icon: Icon(Icons.route_rounded), label: 'History'),
          NavigationDestination(icon: Icon(Icons.menu_rounded), label: 'More'),
        ],
      ),
    );
  }
}

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
      children: [
        const Text('Good to see you', style: TextStyle(color: Color(0xFF667085), fontSize: 14)),
        const SizedBox(height: 5),
        const Text('Your world, in view.', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
        const SizedBox(height: 18),
        Card(
          child: Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              gradient: const LinearGradient(
                colors: [Color(0xFF155EEF), Color(0xFF3985F6)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.radar_rounded, color: Colors.white, size: 30),
                SizedBox(height: 16),
                Text('Live tracking starts with your permission.',
                  style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800)),
                SizedBox(height: 7),
                Text('Connect your phone or a compatible vehicle GPS device.',
                  style: TextStyle(color: Colors.white, height: 1.4)),
              ],
            ),
          ),
        ),
        const SizedBox(height: 18),
        const Text('Quick access', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        const SizedBox(height: 10),
        const Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            QuickTile(icon: Icons.my_location_rounded, title: 'Live Tracking'),
            QuickTile(icon: Icons.directions_car_rounded, title: 'My Vehicles'),
            QuickTile(icon: Icons.people_alt_rounded, title: 'People'),
            QuickTile(icon: Icons.route_rounded, title: 'Trip History'),
          ],
        ),
        const SizedBox(height: 18),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.shield_outlined, color: Color(0xFF155EEF)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Privacy comes first', style: TextStyle(fontWeight: FontWeight.w800)),
                      const SizedBox(height: 4),
                      Text('People can see your location only when you choose to share it.',
                        style: TextStyle(color: Colors.blueGrey.shade700, height: 1.4)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text('Project preview • GPS services are not connected yet.',
          style: TextStyle(color: Colors.blueGrey.shade500, fontSize: 12)),
      ],
    );
  }
}

class QuickTile extends StatelessWidget {
  const QuickTile({super.key, required this.icon, required this.title});
  final IconData icon;
  final String title;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 155,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: Theme.of(context).colorScheme.primary, size: 24),
              const SizedBox(height: 12),
              Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
            ],
          ),
        ),
      ),
    );
  }
}

class FeatureScreen extends StatelessWidget {
  const FeatureScreen({
    super.key,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.details,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final List<String> details;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        CircleAvatar(
          radius: 28,
          backgroundColor: Theme.of(context).colorScheme.primaryContainer,
          child: Icon(icon, size: 28, color: Theme.of(context).colorScheme.primary),
        ),
        const SizedBox(height: 16),
        Text(title, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
        const SizedBox(height: 7),
        Text(subtitle, style: TextStyle(color: Colors.blueGrey.shade700, height: 1.4)),
        const SizedBox(height: 20),
        ...details.map((item) => Card(
          child: ListTile(
            leading: const Icon(Icons.check_circle_outline_rounded),
            title: Text(item),
          ),
        )),
        const SizedBox(height: 12),
        const Card(
          child: Padding(
            padding: EdgeInsets.all(16),
            child: Text('This screen is part of the initial UI scaffold. Its live services will be connected in upcoming development stages.',
              style: TextStyle(height: 1.45)),
          ),
        ),
      ],
    );
  }
}
