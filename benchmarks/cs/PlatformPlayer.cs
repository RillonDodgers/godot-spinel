using Godot;

public partial class PlatformPlayer : CharacterBody2D
{
    [Export] public double Speed { get; set; } = 360;
    [Export] public double JumpForce { get; set; } = 760;
    [Export] public double Gravity { get; set; } = 1700;
    private bool pending, restart;

    public void Respawn(bool fromStart)
    {
        pending = true;
        restart = fromStart;
    }

    public override void _PhysicsProcess(double delta)
    {
        if (pending)
        {
            int section = restart ? 0 : (int)(Position.X / 1280);
            Position = new Vector2(section * 1280 + 144, 490);
            Velocity = Vector2.Zero;
            pending = false;
            return;
        }
        var motion = Velocity;
        motion.X = (float)(Input.GetAxis("ui_left", "ui_right") * Speed);
        if (IsOnFloor())
        {
            if (Input.IsActionJustPressed("ui_accept")) motion.Y = (float)-JumpForce;
        }
        else motion.Y = (float)(motion.Y + Gravity * delta);
        Velocity = motion;
        MoveAndSlide();
    }
}
