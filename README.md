# weblink

## Description

A CLI program for generating and converting clickable URL files.

Each platform has its own file format for clickable files for opening URLs:

* `.desktop` (Linux)
* `.url` (Windows)
* `.webloc` (macOS)

`weblink` can generate and convert between all three.


## Installation

### Pre-requisites

* Ruby

### via git

```shell
  git clone https://github.com/thoran/weblink
  cp weblink/bin/weblink $PATH
```

### via Homebrew

```shell
$ brew tap thoran/tap
$ brew install thoran/tap/weblink
```


## Usage

The general form is:

```
weblink [g(en(erate))|c(on(vert))] [--format FORMAT] [--output PATH] [URL_OR_PATH [OUTPUT_PATH]]
```

The `generate` and `convert` sub-commands can be abbreviated. Input can be supplied as an argument or piped in on STDIN, which is read only where there is no argument. Output goes to STDOUT by default, or to a file when one is given, either as a second argument or with `--output`. An existing file is overwritten only with `--output`.

### Generate

The `generate` sub-command is optional. The format defaults to whatever is native to the current OS, but can be overridden with `--format` or inferred from the extension of the output file.

```shell
$ weblink https://example.com # inferred format (What OS are we on?) to STDOUT
$ weblink generate https://example.com --format url # explicit to STDOUT
$ weblink https://example.com -o ~/Desktop/Example.webloc # inferred format to a file
$ weblink https://example.com ~/Desktop/Example.url # to a file, as a second argument
$ echo https://example.com | weblink --format desktop # via STDIN
```

### Convert

The `convert` sub-command is optional. It will convert an existing shortcut file to another format. The source format is detected from the file extension; the target comes from `--format` or from the extension of the output file.

```shell
$ weblink convert /path/to/example.webloc --format url # explicit format to STDOUT
$ weblink convert /path/to/example.url -o example.desktop # inferred format to file
$ weblink convert /path/to/example.webloc example.url # to a file, as a second argument
$ cat /path/to/example.webloc | weblink convert --format desktop # via STDIN
```

Without a sub-command, an argument ending in `.desktop`, `.url`, or `.webloc` is taken for a file, and `weblink` stops if there is no such file. An address with such an ending needs its scheme, or the `generate` sub-command:

```shell
$ weblink https://example.com/a.url
$ weblink generate example.com/a.url
```


## As a Library

It can also be used as a library.

### Generate

```ruby
web_link = WebLink.new('https://example.com')

web_link.to_desktop
# => #<DotDesktop:>
web_link.to_url
# => #<DotUrl:>
web_link.to_webloc
# => #<DotWebloc:>

web_link.to_webloc.generate
# => #<String:>
web_link.to_url.generate
# => #<String:>
web_link.to_desktop.generate
# => #<String:>
```

### Convert

```ruby
file = File.read('/path/to/example.desktop')
web_link = WebLink.parse(file, format: 'desktop') # explicit format
# or
web_link = WebLink.load('/path/to/example.desktop') # dispatch by file extension
# => #<WebLink:>

file = File.read('/path/to/example.url')
web_link = WebLink.parse(file, format: 'url') # explicit format
# or
web_link = WebLink.load('/path/to/example.url') # dispatch by file extension
# => #<WebLink:>

file = File.read('/path/to/example.webloc')
web_link = WebLink.parse(file, format: 'webloc') # explicit format
# or
web_link = WebLink.load('/path/to/example.webloc') # dispatch by file extension
# => #<WebLink:>

web_link.to_url.generate
# => #<String:>
```


## Contributing

1. Fork it: `https://github.com/thoran/weblink/fork`
2. Create your feature branch: `git checkout -b my-new-feature`
3. Commit your changes: `git commit -am 'Add some feature'`
4. Push to the branch: `git push origin my-new-feature`
5. Create a new pull request


## Dependencies

- [switches.rb](https://github.com/thoran/switches.rb)


## History

`weblink` started life as `weblocator`, a `.webloc`-only tool, and was generalised to cover all three formats. See the `CHANGELOG` for details.


## License

MIT
