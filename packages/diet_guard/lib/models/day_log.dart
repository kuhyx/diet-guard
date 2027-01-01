/// The food log as the app and the PC programs hold it in memory.
library;

import 'package:diet_guard/models/food_entry.dart';

/// The entries of each day, by date key (`YYYY-MM-DD`).
typedef DayLog = Map<String, List<FoodEntry>>;
