using Godot;

public partial class Coin : Area2D
{
    [Export] public int CoinValue { get; set; } = 1;
    public override void _Ready()
    {
        BodyEntered += body => {
            if (body is PlatformPlayer)
            {
                GetNode<Platformer>("../..").Collect((int)GlobalPosition.X, CoinValue);
                QueueFree();
            }
        };
    }
}
