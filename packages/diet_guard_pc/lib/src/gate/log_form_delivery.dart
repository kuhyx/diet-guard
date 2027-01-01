part of 'log_form.dart';

/// The buttons of the log tab that bring the dishes of the catering.
extension DeliveryButtons on LogForm {
  /// The button that offers the dishes of the catering, one by one.
  Future<void> loadDelivery() async {
    if (isDone) return;
    if (isDemo) {
      _safely(() => _say('${Sign.demoOnly} ${Sign.delivery}'));
      return;
    }
    if (_isFetching) return;
    _isDeliveryAsked = true;
    _safely(() => _say('${Sign.busy} ${Sign.delivery}'));
    await _fetchDelivery(kuchnia.refresh);
  }

  /// Offers the dishes of the catering by itself, once a day.
  Future<void> autoloadDelivery() async {
    if (isDemo || _isFetching || isDone) return;
    _isDeliveryAsked = false;
    await _fetchDelivery(kuchnia.refreshOnce);
  }

  Future<void> _fetchDelivery(
    Future<Delivery> Function(DateTime day) fetch,
  ) async {
    _isFetching = true;
    final delivery = await _delivery(fetch);
    _isFetching = false;
    if (isDone) return;
    _safely(() {
      if (delivery.reason != null || delivery.dishes.isEmpty) {
        if (_isDeliveryAsked) _sayNoDelivery(delivery);
        return;
      }
      _offered = dishesInSlotOrder(delivery.dishes, _slots);
      _offerNextDish();
    });
  }

  List<int> get _slots => _today.schedule.current().slots();

  Future<Delivery> _delivery(
    Future<Delivery> Function(DateTime day) fetch,
  ) async {
    try {
      return await fetch(gate.home.now());
    } on Object catch (error) {
      gate.home.warn('catering fetch failed: $error');
      return (
        dishes: const <KuchniaDish>[],
        reason: 'catering fetch failed (unexpected error)',
      );
    }
  }

  void _sayNoDelivery(Delivery delivery) => delivery.reason != null
      ? _say('${Sign.error} ${Sign.delivery}', isError: true)
      : _say('${Sign.empty} ${Sign.delivery}');

  void _offerNextDish([String logged = '']) {
    final dish = _offered.first;
    _offered = _offered.skip(1).toList();
    _clear();
    fields.apply(Kuchnia.nutritionOf(dish), name: dish.name);
    _refreshPreview();
    final more = _offered.isEmpty ? '' : '  +${_offered.length}';
    final before = logged.isEmpty ? '' : '$logged   ';
    _say('$before${Sign.delivery} ${dish.name}$more');
  }

  /// The button that logs the whole delivery: the first click shows the plan,
  /// the second one logs it.
  Future<void> fillAll() async {
    if (isDone) return;
    if (isDemo) {
      _safely(() => _say('${Sign.demoOnly} ${Sign.fillAll}'));
      return;
    }
    if (_isFilling) return;
    final day = _today.key;
    if (_plan.isNotEmpty && _planDay == day) {
      await _confirmPlan();
      return;
    }
    _resetPlan();
    _planDay = day;
    _isFilling = true;
    _safely(() => _say('${Sign.busy} ${Sign.delivery}'));
    final delivery = await _delivery(kuchnia.refresh);
    _isFilling = false;
    if (isDone) return;
    _safely(() => _showPlan(delivery));
  }

  void _showPlan(Delivery delivery) {
    if (delivery.reason != null || delivery.dishes.isEmpty) {
      _sayNoDelivery(delivery);
      return;
    }
    final plan = kuchnia.fillPlan(assignSlots(delivery.dishes, _slots));
    if (plan.isEmpty) {
      _say(_nothingToFill);
      return;
    }
    _plan = plan;
    fillLabel = '${Sign.ok} ${plan.length}';
    final total = pythonSum([for (final item in plan) item.dish.kcal]);
    final names = [
      for (final item in plan) '${slotLabel(item.slot)} ${item.dish.name}',
    ];
    _say(
      '${Sign.delivery} ${plan.length}  ${short(total)} kcal   '
      '${names.join('   ')}',
    );
  }

  Future<void> _confirmPlan() async {
    var isLogged = false;
    _safely(() {
      final plan = kuchnia.fillPlan(_plan);
      _resetPlan();
      if (plan.isEmpty) {
        _say(_nothingToFill);
        return;
      }
      final written = kuchnia.logDishes(plan);
      _say('${Sign.ok} ${Sign.delivery} ${written.length}');
      isLogged = true;
    });
    if (isLogged) await reconcile(_fillTexts);
  }

  void _resetPlan() {
    _plan = const [];
    _planDay = null;
    fillLabel = _fillIdle;
  }
}
