"""IPython startup file: make Markdown/HTML-ish display objects readable in Neovim (Molten).

Molten only shows the text/plain representation of an output, so
`display(Markdown(text))` prints "<IPython.core.display.Markdown object>".
Inside Neovim (the kernel inherits $NVIM) give those objects a readable
text/plain instead: rendered with `rich` when installed, raw markdown otherwise.
Other front ends (VS Code, JupyterLab) are untouched and keep rendering rich output.
Installed to ~/.ipython/profile_default/startup/ by install/66-jupyter.sh.
"""
import os

if os.environ.get("NVIM"):
    try:
        from IPython import get_ipython
        from IPython.display import Markdown

        _ip = get_ipython()
        if _ip is not None:

            def _md_plain(obj, printer, cycle):
                text = obj.data if isinstance(obj.data, str) else str(obj.data)
                try:
                    import io

                    from rich.console import Console
                    from rich.markdown import Markdown as RichMarkdown

                    buf = io.StringIO()
                    # force_jupyter=False: otherwise rich emits its own HTML display_data instead of writing to buf
                    Console(file=buf, width=100, color_system=None, force_terminal=False, force_jupyter=False).print(
                        RichMarkdown(text)
                    )
                    printer.text("\n".join(line.rstrip() for line in buf.getvalue().rstrip().splitlines()))
                except Exception:
                    printer.text(text)

            _ip.display_formatter.formatters["text/plain"].for_type(Markdown, _md_plain)
    except Exception:
        pass
