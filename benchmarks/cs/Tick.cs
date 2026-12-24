using Godot;

public partial class Tick : Node2D
{
    private int ticks;
    public override void _Process(double delta)
    {
        if (++ticks == 300) Position = new Vector2(ticks, 0);
    }
}
