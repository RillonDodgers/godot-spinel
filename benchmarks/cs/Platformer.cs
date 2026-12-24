using Godot;
using System.Collections.Generic;

public partial class Platformer : Node2D
{
    [Export] public int PlatformSpacing { get; set; } = 250;
    [Export] public int PlatformHeight { get; set; } = 108;
    [Export] public int PlatformsPerSection { get; set; } = 4;
    [Export] public string ScorePrefix { get; set; } = "";
    private readonly Dictionary<int, Node2D> sections = new();
    private readonly HashSet<int> collected = new();
    private int center = -1, score, displayed = -1;
    private PlatformPlayer player;

    public override void _Ready()
    {
        player = GetNode<PlatformPlayer>("Player");
        Stream(0);
    }

    public override void _PhysicsProcess(double delta)
    {
        int next = (int)(player.Position.X / 1280);
        if (next != center) Stream(next);
        if (displayed != score)
        {
            displayed = score;
            GetNode<Label>("HUD/Score").Text = ScorePrefix + score;
        }
    }

    public void Collect(int key, int value)
    {
        if (collected.Add(key)) score += value;
    }

    private void Stream(int next)
    {
        for (int i = center - 2; i <= center + 2; i++)
            if (System.Math.Abs(i - next) > 2 && sections.Remove(i, out var old)) old.QueueFree();
        for (int i = next - 2; i <= next + 2; i++)
            if (i >= 0 && !sections.ContainsKey(i)) BuildSection(i);
        center = next;
    }

    private static Node2D Spawn(Node parent, string path, string title, Vector2 pos)
    {
        var child = GD.Load<PackedScene>($"res://{path}.tscn").Instantiate<Node2D>();
        child.Name = title;
        child.Position = pos;
        parent.AddChild(child);
        return child;
    }

    private void BuildSection(int index)
    {
        var section = Spawn(this, "section", $"Section{index}", new Vector2(index * 1280, 0));
        sections[index] = section;
        int seed = index * 7919 % 101;
        int count = Mathf.Clamp(PlatformsPerSection, 0, 6);
        int spacing = Mathf.Clamp(PlatformSpacing, 164, 825 / Mathf.Max(1, count - 1));
        for (int step = 0; step < count; step++)
        {
            int x = 340 + step * spacing + seed * (step + 1) % 31;
            int height = Mathf.Clamp(PlatformHeight, 60, 220) + seed * (step + 3) % 24;
            if (seed % 3 == 0)
            {
                if (step is 1 or 3) height += 102;
                if (step == 2) height += 204;
            }
            else if (seed % 3 == 1)
            {
                if (step is 1 or 2) height += 102;
            }
            else
            {
                if (step == 2) height += 102;
                if (step == 3) height += 204;
            }
            Spawn(section, "platform", $"Platform{step}", new Vector2(x, 540 - height));
            if (!collected.Contains(index * 1280 + x))
                Spawn(section, "coin", $"Coin{step}", new Vector2(x, 496 - height));
        }
        Spawn(section, "hazard", "Hazard", new Vector2(800 + seed, 520));
    }
}
