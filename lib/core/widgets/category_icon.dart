import 'package:material_ui/material_ui.dart';

/// Const icons for category `iconKey`s, so release builds can tree-shake icons.
const categoryIcons = <String, IconData>{
  'work': Icons.work_outline,
  'interest': Icons.trending_up,
  'income': Icons.payments_outlined,
  'home': Icons.home_outlined,
  'groceries': Icons.shopping_cart_outlined,
  'utilities': Icons.bolt_outlined,
  'transport': Icons.directions_car_outlined,
  'health': Icons.local_hospital_outlined,
  'insurance': Icons.shield_outlined,
  'dining': Icons.restaurant_outlined,
  'entertainment': Icons.movie_outlined,
  'shopping': Icons.shopping_bag_outlined,
  'subscriptions': Icons.autorenew,
  'travel': Icons.flight_takeoff,
  'savings': Icons.savings_outlined,
  'debt': Icons.credit_score_outlined,
};

IconData categoryIcon(String? key) => categoryIcons[key] ?? Icons.label_outline;
