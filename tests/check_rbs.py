"""Check generated Ruby/RBS agreement and actual pins in the installed Spinel."""
from pathlib import Path
import re
import subprocess
import tempfile


def probe(directory, signatures, body, rejected):
    source = directory / "example.rb"
    source.write_text(body)
    result = subprocess.run(["spinel", source, "--rbs", signatures, "--strict-rbs",
                             "-c", "-o", directory / "example.c"], capture_output=True, text=True)
    if rejected:
        assert result.returncode and "seed contradicted" in result.stderr, result.stderr
    else:
        assert result.returncode == 0, result.stderr


def main():
    signatures = Path("build/bindings.rbs")
    subprocess.run(["ruby", "-rrbs", "-e", "RBS::Parser.parse_signature(File.read(ARGV[0]))", signatures],
                   check=True)
    subprocess.run(["rbs", "-I", signatures, "validate"], check=True)
    ruby = Path("build/bindings.rb").read_text()
    rbs = signatures.read_text()
    for klass, parent, body in re.findall(r"^  class (\w+)( < \w+)?\n(.*?)^  end$", rbs, re.M | re.S):
        if klass == "BlockSignal":
            continue
        match = re.search(rf"^  class {klass}{parent}\n(.*?)^  end$", ruby, re.M | re.S)
        assert match, klass
        methods = dict(re.findall(r"^    def ([\w.=]+)(?:\((.*?)\))?$", match[1], re.M))
        for name, args in re.findall(r"^    def ([\w.=]+): \((.*?)\)", body, re.M):
            params = methods.pop(name)
            assert len(params.split(", ")) == len(args.split(", ")) and bool(params) == bool(args), name
            assert params.count(" = ") == sum(t.startswith("?") for t in args.split(", ")), name
        assert not methods.keys() - {"__bind", "__native_id"}, methods
    with tempfile.TemporaryDirectory() as tmp:
        directory = Path(tmp)
        for value in ("7", '"bad"'):
            probe(directory, "build/spinel.rbs", f"""module Godot
  class CanvasItem
    def get_z_index
      {value}
    end
  end
end
puts Godot::CanvasItem.new.get_z_index
""", value != "7")
        # Spinel enforces block method returns, but drops an unknown class.
        probe(directory, signatures, """module Godot
  class BlockSignal
    def connect(&block)
      1
    end
  end
end
puts Godot::BlockSignal.new.connect { 1 }
""", True)
        lookup = """module Godot
  class Node
    def get_label(path)
      1
    end
  end
end
puts Godot::Node.new.get_label("x")
"""
        probe(directory, signatures, lookup, False)
        probe(directory, signatures, "module Godot; class Label; end; end\n" + lookup, True)
    print("PASS: generated RBS, inheritance, arities, defaults and Spinel pin probes")


if __name__ == "__main__":
    main()
