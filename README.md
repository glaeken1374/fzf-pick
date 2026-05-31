# fzf-pick

A reusable Bash function that wraps [fzf](https://github.com/junegunn/fzf) into a drop-down autocomplete with debounced live reload, preview pane, and multi-select.

## Requirements

- `fzf` — `sudo apt install fzf` / `brew install fzf`

## Quick start

```bash
# Run the built-in demo
./fzf-pick.sh

# Source it in your own script
source ./fzf-pick.sh

choice=$(printf 'apple\nbanana\ncherry\n' | fzf_pick --prompt "Fruit > ")
echo "You picked: $choice"
```

## Usage

```
fzf_pick [options]

  --prompt   TEXT    Input prompt text              (default: "Pick > ")
  --header   TEXT    Header line above list         (default: none)
  --source   CMD     Shell command that emits options, one per line.
                     Receives the current query as $1.
                     Omit to read from stdin instead.
  --debounce MS      Wait this long after last keystroke before reloading
                     (default: 200)
  --height   PCT     Drop-down height as % of terminal (default: 40%)
  --preview  CMD     Command run on the highlighted item.
                     {} = selected item, {q} = current query.
  --multi            Allow multi-select with Tab. Prints one line per item.
```

Returns 0 on selection, 1 on cancel (Ctrl-C / Esc).

## Examples

### Static list (stdin)

```bash
source ./fzf-pick.sh

choice=$(printf 'start\nstop\nrestart\nstatus\n' | fzf_pick --prompt "Action > ")
```

### Dynamic source with debounce

```bash
source ./fzf-pick.sh

my_source() {
  local query="${1:-}"
  echo "-- create new --"
  git branch --sort=-committerdate --format='%(refname:short)' 2>/dev/null \
    | grep -i "$query"
}
export -f my_source

choice=$(fzf_pick \
  --prompt   "Branch > " \
  --source   "my_source" \
  --debounce 150)
```

`--source` disables fzf's own filtering so your function owns the search. The debounce prevents re-running on every keystroke — the source only fires after the user pauses.

### With preview pane

```bash
source ./fzf-pick.sh

choice=$(fzf_pick \
  --prompt  "File > " \
  --source  "find . -type f | grep -i {q}" \
  --preview "head -40 {}")
```

### Multi-select

```bash
source ./fzf-pick.sh

# Tab to mark, Enter to confirm — prints one selected item per line
selections=$(fzf_pick \
  --prompt "Files > " \
  --source "find . -name '*.sh' | grep -i {q}" \
  --multi)

while IFS= read -r file; do
  echo "selected: $file"
done <<< "$selections"
```

## How debounce works

When `--source` is set, fzf's client-side filtering is disabled (`--disabled`) and the source command owns filtering instead. On every keystroke fzf fires a `reload` — but with `sleep 0.2` prepended, any reload that starts before the previous one finishes kills the previous process. This means `my_source` only runs after the user pauses for 200 ms, preventing bursts of calls to slow sources (APIs, databases, etc.).

```
keystroke → sleep 0.2 starts
keystroke → previous sleep killed, new sleep 0.2 starts
keystroke → previous sleep killed, new sleep 0.2 starts
        [pause 200ms]
              → source runs, list updates
```
