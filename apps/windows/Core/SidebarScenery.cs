namespace YoruMimizuku.Core;

public static class SidebarScenery
{
    public static bool IsVisible(bool enabled, double viewportHeight, double contentHeight) =>
        enabled && viewportHeight - contentHeight >= DesignMetrics.SceneryHeight;
}
