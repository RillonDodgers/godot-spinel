using Godot;

public partial class KernelBench : Node2D
{
    private sealed class Particle(int x)
    {
        public readonly int X = x;
    }

    public override void _Ready()
    {
        double x = 1, y = 2;
        var v = new Vector2(1, 2);
        switch ((int)Position.X)
        {
            case 0:
                for (int i = 0; i < 500000; i++)
                {
                    y -= x * 0.001;
                    x += y * 0.001;
                }
                break;
            case 1:
                for (int i = 0; i < 200000; i++)
                    v = new Vector2(v.X + v.Y, -v.X);
                x = v.X;
                y = v.Y;
                break;
            case 2:
                for (int i = 0; i < 200000; i++)
                {
                    float old = v.X;
                    v.X += v.Y;
                    v.Y = -old;
                }
                x = v.X;
                y = v.Y;
                break;
            case 3:
                Position = v;
                for (int i = 0; i < 50000; i++)
                {
                    var p = Position;
                    p.X += p.Y;
                    Position = p;
                }
                x = Position.X;
                break;
            case 4:
                var pool = new Particle[256];
                for (int i = 0; i < 256; i++) pool[i] = new Particle(i);
                for (int i = 0; i < 100000; i++)
                {
                    int slot = i % 256;
                    pool[slot] = new Particle(pool[slot].X + 1);
                }
                x = 0;
                foreach (var item in pool) x += item.X;
                break;
        }
        Position = new Vector2((float)x, (float)y);
    }
}
