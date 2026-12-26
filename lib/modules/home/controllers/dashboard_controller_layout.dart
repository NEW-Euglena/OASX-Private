part of 'dashboard_controller.dart';

extension HomeDashboardLayoutX on HomeDashboardController {
  void _loadWorkbenchPanels() {
    final rawHeight = _storage.read(StorageKey.homeLogHeight.name);
    if (rawHeight is num && rawHeight.isFinite) {
      logHeight.value = rawHeight.toDouble().clamp(160.0, 1200.0);
    }
    dockLogsBelow.value =
        _storage.read(StorageKey.homeDockLogsBelow.name) == true;
    workbenchSidebarCollapsed.value =
        _storage.read(StorageKey.homeWorkbenchSidebarCollapsed.name) == true;
    final saved = _storage.read(StorageKey.homeSidebarTab.name);
    activeWorkbenchSidebarTab.value = HomeWorkbenchTab.values.firstWhere(
      (tab) => tab.name == saved && isHomeWorkbenchSidebarTab(tab),
      orElse: () => HomeWorkbenchTab.logs,
    );
  }

  void setWorkbenchSidebarCollapsed(bool value) {
    workbenchSidebarCollapsed.value = value;
    _storage.write(StorageKey.homeWorkbenchSidebarCollapsed.name, value);
  }

  void setLogsBelow(bool value) {
    dockLogsBelow.value = value;
    _storage.write(StorageKey.homeDockLogsBelow.name, value);
  }

  void setLogHeight(double value) {
    if (!value.isFinite) return;
    logHeight.value = value.clamp(160.0, 1200.0);
    _storage.write(StorageKey.homeLogHeight.name, logHeight.value);
  }

  void resetWorkbenchLayout() {
    setWorkbenchCollectionWidth(kHomeWorkbenchDefaultCollectionWidth);
    setWorkbenchSplitRatio(kHomeWorkbenchDefaultSplitRatio);
    setLogHeight(240);
    setWorkbenchSidebarCollapsed(false);
    setLogsBelow(false);
    activeWorkbenchSidebarTab.value = HomeWorkbenchTab.logs;
    _storage.write(StorageKey.homeSidebarTab.name, HomeWorkbenchTab.logs.name);
    pinnedLogScript.value = '';
  }

  /// Returns the persisted collection width after sanitizing the stored value.
  void _loadWorkbenchCollectionWidth() {
    final storedWidth = _storage.read(
      StorageKey.homeWorkbenchCollectionWidth.name,
    );
    workbenchCollectionWidth.value = sanitizeHomeWorkbenchCollectionWidth(
      storedWidth,
    );
  }

  /// Persists the latest valid collection width.
  void setWorkbenchCollectionWidth(double value) {
    final normalized = sanitizeHomeWorkbenchCollectionWidth(value);
    if ((workbenchCollectionWidth.value - normalized).abs() < 0.0001) {
      return;
    }
    workbenchCollectionWidth.value = normalized;
    _storage.write(StorageKey.homeWorkbenchCollectionWidth.name, normalized);
  }

  /// Returns the persisted split ratio after sanitizing the stored value.
  void _loadWorkbenchSplitRatio() {
    final storedRatio = _storage.read(StorageKey.homeWorkbenchSplitRatio.name);
    workbenchSplitRatio.value = sanitizeHomeWorkbenchSplitRatio(storedRatio);
  }

  /// Persists the latest valid three-pane split ratio.
  void setWorkbenchSplitRatio(double value) {
    final normalized = sanitizeHomeWorkbenchSplitRatio(value);
    if ((workbenchSplitRatio.value - normalized).abs() < 0.0001) {
      return;
    }
    workbenchSplitRatio.value = normalized;
    _storage.write(StorageKey.homeWorkbenchSplitRatio.name, normalized);
  }
}
