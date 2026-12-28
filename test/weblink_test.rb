# test/weblink_test.rb

require 'minitest/autorun'
require 'open3'
require 'pty'
require 'rbconfig'
require 'tmpdir'

WEBLINK_PATH = File.expand_path('../bin/weblink', __dir__)

# Loaded into a module because the program's own format() would otherwise replace Kernel#format.
Program = Module.new
load WEBLINK_PATH, Program

def weblink(*arguments)
  PTY.open do |_, terminal|
    output = IO.popen([RbConfig.ruby, WEBLINK_PATH, *arguments, in: terminal, err: [:child, :out]], &:read)
    [output, $?]
  end
end

def weblink_with_stdin(input, *arguments)
  Open3.capture2e(RbConfig.ruby, WEBLINK_PATH, *arguments, stdin_data: input)
end

def default_format_on(host_os)
  original = RbConfig::CONFIG['host_os']
  RbConfig::CONFIG['host_os'] = host_os
  Object.new.extend(Program).send(:default_format)
ensure
  RbConfig::CONFIG['host_os'] = original
end

describe 'weblink' do
  let(:url){'https://example.com/a?b=1'}
  let(:web_link){Program::WebLink.new(url)}
  let(:desktop){web_link.to_desktop.generate}
  let(:dot_url){web_link.to_url.generate}
  let(:webloc){web_link.to_webloc.generate}

  def in_directory_with(files)
    Dir.mktmpdir do |directory|
      Dir.chdir(directory) do
        files.each{|name, content| File.write(name, content)}
        yield
      end
    end
  end

  describe 'the formats' do
    it 'generates .desktop' do
      _(desktop).must_equal <<~DESKTOP
        [Desktop Entry]
        Type=Link
        Name=https://example.com/a?b=1
        URL=https://example.com/a?b=1
        Icon=text-html
      DESKTOP
    end

    it 'generates .url' do
      _(dot_url).must_equal <<~INI
        [InternetShortcut]
        URL=https://example.com/a?b=1
        IconIndex=0
      INI
    end

    it 'generates .webloc' do
      _(webloc).must_equal <<~XML
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
          <key>URL</key>
          <string>https://example.com/a?b=1</string>
        </dict>
        </plist>
      XML
    end

    it 'generates .webloc as a valid property list' do
      skip 'plutil is only on macOS' unless File.executable?('/usr/bin/plutil')
      output, status = Open3.capture2e('/usr/bin/plutil', '-lint', '-', stdin_data: webloc)
      _(status.success?).must_equal true, output
    end

    %w{desktop url webloc}.each do |format|
      it "round-trips an address through .#{format}" do
        content = web_link.send("to_#{format}").generate
        _(Program::WebLink.parse(content, format: format)&.url).must_equal url
      end

      it "parses content without an address as nil for .#{format}" do
        _(Program::WebLink.parse('nothing here', format: format)).must_be_nil
      end

      it "loads .#{format} by its extension" do
        in_directory_with("example.#{format}" => web_link.send("to_#{format}").generate) do
          _(Program::WebLink.load("example.#{format}").url).must_equal url
        end
      end
    end

    it 'parses an unknown format as nil' do
      _(Program::WebLink.parse(dot_url, format: 'txt')).must_be_nil
    end
  end

  describe 'an address with characters XML reserves' do
    let(:url){'https://example.com/?a=1&b=<2>&c=&amp;'}

    it 'is escaped in .webloc' do
      _(webloc).must_include '<string>https://example.com/?a=1&amp;b=&lt;2&gt;&amp;c=&amp;amp;</string>'
    end

    it 'gives a valid property list' do
      skip 'plutil is only on macOS' unless File.executable?('/usr/bin/plutil')
      output, status = Open3.capture2e('/usr/bin/plutil', '-lint', '-', stdin_data: webloc)
      _(status.success?).must_equal true, output
    end

    %w{desktop url webloc}.each do |format|
      it "round-trips through .#{format}" do
        content = web_link.send("to_#{format}").generate
        _(Program::WebLink.parse(content, format: format)&.url).must_equal url
      end
    end

    it 'converts from .url to .webloc and .desktop, and back' do
      content = dot_url
      %w{webloc desktop webloc url}.each do |format|
        content, _ = weblink_with_stdin(content, 'convert', '-f', format)
      end
      _(content).must_equal dot_url
    end
  end

  describe 'the default format' do
    {'darwin24' => 'webloc', 'mingw32' => 'url', 'linux-gnu' => 'desktop', 'freebsd14' => 'desktop', 'solaris2' => 'url'}.each do |host_os, format|
      it "is .#{format} on #{host_os}" do
        _(default_format_on(host_os)).must_equal format
      end
    end
  end

  describe 'generating from an argument' do
    it 'uses the default format without a switch' do
      output, _ = weblink(url)
      _(output).must_equal web_link.send("to_#{default_format_on(RbConfig::CONFIG['host_os'])}").generate
    end

    %w{g gen generate}.each do |command|
      it "accepts #{command}" do
        output, _ = weblink(command, url, '-f', 'url')
        _(output).must_equal dot_url
      end
    end

    it 'takes the format from the extension of the output, and prints nothing' do
      in_directory_with({}) do
        output, _ = weblink(url, '-o', 'example.desktop')
        _(output).must_equal ''
        _(File.read('example.desktop')).must_equal desktop
      end
    end

    it 'prefers --format to the extension of the output' do
      in_directory_with({}) do
        weblink(url, '--output', 'example.desktop', '--format', 'url')
        _(File.read('example.desktop')).must_equal dot_url
      end
    end
  end

  describe 'switches before the address or path' do
    it 'generates' do
      output, _ = weblink('-f', 'url', url)
      _(output).must_equal dot_url
    end

    it 'generates with the sub-command on either side' do
      [['g', '-f', 'url', url], ['-f', 'url', 'g', url]].each do |arguments|
        output, _ = weblink(*arguments)
        _(output).must_equal dot_url
      end
    end

    it 'generates to a file' do
      in_directory_with({}) do
        weblink('-o', 'example.desktop', url)
        _(File.read('example.desktop')).must_equal desktop
      end
    end

    it 'converts, with and without the sub-command' do
      in_directory_with('example.url' => dot_url) do
        [['-f', 'desktop', 'example.url'], ['c', '-f', 'desktop', 'example.url'], ['-f', 'desktop', 'c', 'example.url']].each do |arguments|
          output, _ = weblink(*arguments)
          _(output).must_equal desktop
        end
      end
    end

    it 'converts stdin with the sub-command after them' do
      output, status = weblink_with_stdin('nothing here', '-f', 'url', 'convert')
      _(output).must_equal "Could not parse input\n"
      _(status.exitstatus).must_equal 1
    end
  end

  describe 'converting a file' do
    it 'converts an existing file without a sub-command' do
      in_directory_with('example.url' => dot_url) do
        output, _ = weblink('example.url', '-f', 'desktop')
        _(output).must_equal desktop
      end
    end

    %w{c conv convert}.each do |command|
      it "accepts #{command}" do
        in_directory_with('example.webloc' => webloc) do
          output, _ = weblink(command, 'example.webloc', '-f', 'url')
          _(output).must_equal dot_url
        end
      end
    end

    it 'takes the format from the extension of the output' do
      in_directory_with('example.url' => dot_url) do
        weblink('convert', 'example.url', '-o', 'example.webloc')
        _(File.read('example.webloc')).must_equal webloc
      end
    end

    it 'stops upon a missing file' do
      in_directory_with({}) do
        output, status = weblink('convert', 'missing.url', '-f', 'desktop')
        _(output).must_equal "File not found: missing.url\n"
        _(status.exitstatus).must_equal 1
      end
    end
  end

  describe 'a missing shortcut file without a sub-command' do
    it 'stops, whichever the format' do
      in_directory_with({}) do
        ['missing.desktop', 'missing.url', 'missing.webloc', 'MISSING.URL', './missing.url', 'folder/missing.url'].each do |path|
          output, status = weblink(path, '-f', 'url')
          _(output).must_equal "File not found: #{path}\n"
          _(status.exitstatus).must_equal 1
        end
      end
    end

    it 'stops where stdin is not a terminal' do
      in_directory_with({}) do
        output, status = weblink_with_stdin(dot_url, 'missing.webloc', '-f', 'url')
        _(output).must_equal "File not found: missing.webloc\n"
        _(status.exitstatus).must_equal 1
      end
    end

    it 'leaves the output unwritten' do
      in_directory_with({}) do
        weblink('missing.webloc', '-o', 'example.url')
        _(Dir.children('.')).must_be_empty
      end
    end

    it 'suggests https:// where it could be an address' do
      in_directory_with({}) do
        output, status = weblink('example.com/a.url', '-f', 'url')
        _(output).must_equal "File not found: example.com/a.url (if it's an address, begin it with https://)\n"
        _(status.exitstatus).must_equal 1
      end
    end

    it 'suggests nothing where the sub-command is given' do
      in_directory_with({}) do
        output, _ = weblink('convert', 'example.com/a.url', '-f', 'url')
        _(output).must_equal "File not found: example.com/a.url\n"
      end
    end
  end

  describe 'an address which ends as a shortcut file does' do
    it 'is generated from where it has a scheme' do
      ['https://example.com/a.url', 'HTTPS://example.com/a.webloc', 'file:///a.desktop'].each do |address|
        output, status = weblink(address, '-f', 'url')
        _(output).must_equal Program::WebLink.new(address).to_url.generate
        _(status.exitstatus).must_equal 0
      end
    end

    it 'is generated from with the sub-command' do
      output, _ = weblink('generate', 'example.com/a.url', '-f', 'url')
      _(output).must_equal Program::WebLink.new('example.com/a.url').to_url.generate
    end
  end

  describe 'a second argument' do
    it 'is the output when converting, with and without the sub-command' do
      [[], ['convert']].each do |sub_command|
        in_directory_with('example.url' => dot_url) do
          output, status = weblink(*sub_command, 'example.url', 'example.desktop')
          _(output).must_equal ''
          _(status.exitstatus).must_equal 0
          _(File.read('example.desktop')).must_equal desktop
        end
      end
    end

    it 'is the output when generating, with and without the sub-command' do
      [[], ['generate']].each do |sub_command|
        in_directory_with({}) do
          output, status = weblink(*sub_command, url, 'example.desktop')
          _(output).must_equal ''
          _(status.exitstatus).must_equal 0
          _(File.read('example.desktop')).must_equal desktop
        end
      end
    end

    it 'is the output where stdin is not a terminal' do
      in_directory_with('example.url' => dot_url) do
        weblink_with_stdin('', 'example.url', 'example.desktop')
        _(File.read('example.desktop')).must_equal desktop
      end
    end

    it 'gives way to --format for the format' do
      in_directory_with({}) do
        weblink(url, 'example.txt', '-f', 'url')
        _(File.read('example.txt')).must_equal dot_url
      end
    end

    it 'is refused where the file exists' do
      in_directory_with('a.webloc' => webloc, 'b.webloc' => 'untouched') do
        output, status = weblink('a.webloc', 'b.webloc')
        _(output).must_equal "Output already exists: b.webloc (use --output to overwrite it)\n"
        _(status.exitstatus).must_equal 1
        _(File.read('b.webloc')).must_equal 'untouched'
      end
    end

    it 'is refused where it is an address' do
      output, status = weblink(url, 'https://example.com/b.url')
      _(output).must_equal "Output is an address: https://example.com/b.url\n"
      _(status.exitstatus).must_equal 1
    end

    it 'is refused beside --output' do
      in_directory_with({}) do
        output, status = weblink(url, 'a.url', '-o', 'b.url')
        _(output).must_equal "Output given twice: a.url, b.url\n"
        _(status.exitstatus).must_equal 1
        _(Dir.children('.')).must_be_empty
      end
    end
  end

  describe 'a third argument' do
    it 'is refused, with and without the sub-command' do
      [[], ['generate'], ['convert']].each do |sub_command|
        in_directory_with('a.url' => dot_url) do
          output, status = weblink(*sub_command, 'a.url', 'b.url', 'c.url')
          _(output).must_equal "Too many arguments: c.url\n"
          _(status.exitstatus).must_equal 1
          _(Dir.children('.')).must_equal ['a.url']
        end
      end
    end
  end

  describe '--output' do
    it 'overwrites an existing file' do
      in_directory_with('example.url' => 'old') do
        weblink(url, '-o', 'example.url')
        _(File.read('example.url')).must_equal dot_url
      end
    end
  end

  describe 'whitespace around an address' do
    it 'is dropped from a file holding one' do
      in_directory_with('unix.txt' => "#{url}\n", 'windows.txt' => "#{url}\r\n", 'blank_line.txt' => "#{url}\n\n") do
        Dir.children('.').each do |filename|
          output, _ = weblink('generate', filename, '-f', 'url')
          _(output).must_equal dot_url
        end
      end
    end

    it 'is dropped from stdin' do
      output, _ = weblink_with_stdin(" #{url}\n\n", '-f', 'url')
      _(output).must_equal dot_url
    end

    it 'is dropped where a shortcut has Windows line endings' do
      [desktop, dot_url, webloc].each do |content|
        output, _ = weblink_with_stdin(content.gsub("\n", "\r\n"), 'convert', '-f', 'url')
        _(output).must_equal dot_url
      end
    end

    it 'is dropped from within a .webloc' do
      content = webloc.sub('</string>', "\n</string>")
      _(Program::WebLink.parse(content, format: 'webloc').url).must_equal url
    end
  end

  describe 'an empty address' do
    def must_be_refused(output, status)
      _(output).must_equal "No address given\n"
      _(status.exitstatus).must_equal 1
    end

    it 'is refused from stdin' do
      ['', "\n"].each do |input|
        must_be_refused(*weblink_with_stdin(input, '-f', 'url'))
      end
    end

    it 'is refused from a file' do
      in_directory_with('empty.txt' => '') do
        must_be_refused(*weblink('generate', 'empty.txt', '-f', 'url'))
      end
    end

    it 'is refused from a shortcut' do
      must_be_refused(*weblink_with_stdin(webloc.sub(url, ''), 'convert', '-f', 'url'))
    end

    it 'leaves the output unwritten' do
      in_directory_with({}) do
        weblink_with_stdin('', '-o', 'example.url')
        _(File.exist?('example.url')).must_equal false
      end
    end
  end

  describe 'an argument where stdin is not a terminal' do
    it 'converts the path, with and without the sub-command' do
      in_directory_with('example.url' => dot_url) do
        [['convert', 'example.url', '-f', 'desktop'], ['example.url', '-f', 'desktop']].each do |arguments|
          output, _ = weblink_with_stdin('', *arguments)
          _(output).must_equal desktop
        end
      end
    end

    it 'converts the path to a file' do
      in_directory_with('example.url' => dot_url) do
        weblink_with_stdin('', 'convert', 'example.url', '-o', 'example.webloc')
        _(File.read('example.webloc')).must_equal webloc
      end
    end

    it 'stops upon a missing file' do
      in_directory_with({}) do
        output, status = weblink_with_stdin('', 'convert', 'missing.url', '-f', 'desktop')
        _(output).must_equal "File not found: missing.url\n"
        _(status.exitstatus).must_equal 1
      end
    end

    it 'generates from the address, with and without the sub-command' do
      [['generate', url, '-f', 'url'], [url, '-f', 'url']].each do |arguments|
        output, _ = weblink_with_stdin('', *arguments)
        _(output).must_equal dot_url
      end
    end

    it 'is preferred to what stdin holds' do
      other = Program::WebLink.new('https://example.com/other').to_webloc.generate
      output, _ = weblink_with_stdin(other, url, '-f', 'url')
      _(output).must_equal dot_url
    end

    it 'is used without waiting for stdin to close' do
      IO.pipe do |reader, _|
        IO.popen([RbConfig.ruby, WEBLINK_PATH, url, '-f', 'url', in: reader, err: [:child, :out]]) do |io|
          finished = io.wait_readable(10)
          Process.kill('TERM', io.pid) unless finished
          _(io.read).must_equal dot_url
        end
      end
    end
  end

  describe 'reading stdin' do
    it 'generates from an address' do
      output, _ = weblink_with_stdin("#{url}\n", '-f', 'desktop')
      _(output).must_equal desktop
    end

    it 'generates with the sub-command' do
      output, _ = weblink_with_stdin("#{url}\n", 'g', '-f', 'url')
      _(output).must_equal dot_url
    end

    it 'converts each format without a sub-command' do
      [desktop, dot_url, webloc].each do |content|
        output, _ = weblink_with_stdin(content, '-f', 'url')
        _(output).must_equal dot_url
      end
    end

    it 'converts to a file with the sub-command' do
      in_directory_with({}) do
        weblink_with_stdin(dot_url, 'convert', '-o', 'example.webloc')
        _(File.read('example.webloc')).must_equal webloc
      end
    end

    it 'stops upon converting what it cannot parse' do
      output, status = weblink_with_stdin('nothing here', 'convert', '-f', 'url')
      _(output).must_equal "Could not parse input\n"
      _(status.exitstatus).must_equal 1
    end
  end
end
