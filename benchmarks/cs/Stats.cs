using Godot;
using System;

public partial class Stats : Node
{
    public override void _ExitTree() =>
        GD.Print($"GCSTAT {GC.CollectionCount(0)} {GC.CollectionCount(2)} {GC.GetTotalPauseDuration().Ticks / 10}");
}
