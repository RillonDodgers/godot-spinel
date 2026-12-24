using Godot;

public partial class Hazard : Area2D
{
    [Export] public bool RestartFromStart { get; set; }
    public override void _Ready()
    {
        BodyEntered += body => {
            if (body is PlatformPlayer player) player.Respawn(RestartFromStart);
        };
    }
}
