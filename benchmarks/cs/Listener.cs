using Godot;

public partial class Listener : Node2D
{
    private int calls;
    public override void _Ready()
    {
        Hidden += () => {
            if (++calls == 20000) Position = new Vector2(calls, 0);
        };
    }
}
