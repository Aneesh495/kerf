# Unit tests for visualization subsystem: TerminalRenderer and SVGExporter

{ describe, test-case, assert, assert-approx } = require './test_runner_utils'
Point2D = require '../src/geometry2d/point2d'
Polygon2D = require '../src/geometry2d/polygon2d'
Segment2D = require '../src/geometry2d/segment2d'
SliceLayer = require '../src/slicing/slice_layer'
{ IslandNode } = require '../src/slicing/topology_tree'
AsciiArt = require '../src/vis/ascii_art'
TerminalRenderer = require '../src/vis/terminal_renderer'
SVGExporter = require '../src/vis/svg_exporter'

describe "ASCII Art and Terminal Formatting", ->
  test-case "formats banners and structured statistical tables", ->
    assert.ok AsciiArt.BANNER.length > 20
    assert.ok AsciiArt.TAGLINE.includes("slicing")

    table = AsciiArt.format-table [
      ["Metric A", "100.0"]
      ["Long Metric Name", "Success"]
    ]
    assert.ok table.includes("Metric A")
    assert.ok table.includes("Long Metric Name")

describe "Terminal Slice Preview", ->
  test-case "renders ANSI 256-color layer slice to string buffer", ->
    layer = new SliceLayer 0, 0.2, 0.2
    square = new Polygon2D [
      new Point2D 0, 0
      new Point2D 10, 0
      new Point2D 10, 10
      new Point2D 0, 10
    ]
    island = new IslandNode square
    layer.add-island island
    layer.infill-paths.push new Segment2D(new Point2D(2, 2), new Point2D(8, 8))

    preview = TerminalRenderer.render-layer layer, 40, 20
    assert.ok preview.includes("Layer 0 Preview")
    assert.ok preview.includes("|") # Border characters

describe "SVG Vector Export", ->
  test-case "generates valid SVG XML string with perimeters and infill groups", ->
    layer = new SliceLayer 5, 1.0, 0.2
    square = new Polygon2D [
      new Point2D 0, 0
      new Point2D 20, 0
      new Point2D 20, 20
      new Point2D 0, 20
    ]
    island = new IslandNode square
    layer.add-island island
    layer.infill-paths.push new Segment2D(new Point2D(5, 5), new Point2D(15, 15))

    svg-text = SVGExporter.export-layer-to-svg layer
    assert.ok svg-text.starts-with("<svg")
    assert.ok svg-text.endsWith("</svg>")
    assert.ok svg-text.includes("id=\"outer-boundaries\"")
    assert.ok svg-text.includes("id=\"infill\"")

  test-case "fits rendered travel paths with and without an island outline", ->
    layer = new SliceLayer 2, 0.4, 0.2
    layer.travel-moves.push new Segment2D(new Point2D(-5, -5), new Point2D(10, 10))
    opts = {width: 100, height: 100, margin: 10}
    expected = '<line x1="10.00" y1="90.00" x2="90.00" y2="10.00"/>'
    assert.ok (SVGExporter.export-layer-to-svg layer, opts).includes expected

    layer.add-island new IslandNode new Polygon2D [
      new Point2D 0, 0
      new Point2D 5, 0
      new Point2D 5, 5
      new Point2D 0, 5
    ]
    assert.ok (SVGExporter.export-layer-to-svg layer, opts).includes expected

describe "SVG preview CLI", ->
  test-case "rejects a missing SVG export path instead of silently succeeding", ->
    { spawn-sync } = require 'node:child_process'
    fs = require 'node:fs'
    path = require 'node:path'
    os = require 'node:os'
    dir = fs.mkdtemp-sync(path.join(os.tmpdir!, 'kerf-svg-'))
    cli = path.resolve(__dirname, '../bin/kerf')
    mesh = path.resolve(__dirname, '../samples/calibration_cube.stl')
    run = (rest) -> spawn-sync process.exec-path, [cli, 'preview', mesh].concat(rest), { cwd: dir, encoding: 'utf8' }
    try
      for args in [['--svg'], ['--svg', '--preview']]
        result = run args
        assert.equal result.status, 1
        assert.ok result.stderr.includes('--svg requires an output path')
      assert.deep-equal fs.readdir-sync(dir), []
      accepted = run ['--svg', 'layer.svg', '--layer', '1']
      assert.equal accepted.status, 0, accepted.stderr
      assert.ok fs.read-file-sync(path.join(dir, 'layer.svg'), 'utf8').starts-with('<svg')
    finally
      fs.rm-sync(dir, { recursive: true, force: true })

describe "Infill density CLI", ->
  test-case "rejects malformed densities instead of slicing with a different value", ->
    { spawn-sync } = require 'node:child_process'
    path = require 'node:path'
    cli = path.resolve(__dirname, '../bin/kerf')
    mesh = path.resolve(__dirname, '../samples/calibration_cube.stl')
    run = (rest) -> spawn-sync process.exec-path, [cli, 'preview', mesh].concat(rest), { encoding: 'utf8' }
    for args in [['--infill'], ['--infill', '0.25oops'], ['--infill', 'NaN'], ['--infill', '-0.1'], ['--infill', '1.1'], ['--infill', '0x1']]
      result = run args
      assert.equal result.status, 1, args.join(' ')
      assert.ok result.stderr.includes('--infill must be a finite number from 0 to 1')
    for [density, label] in [['0', '0%'], ['.25', '25%'], ['1', '100%']]
      accepted = run ['--infill', density]
      assert.equal accepted.status, 0, accepted.stderr
      assert.ok accepted.stdout.includes(label + ' (rectilinear)')


describe "Perimeter count CLI", ->
  test-case "rejects perimeter counts the slicer cannot represent", ->
    { spawn-sync } = require 'node:child_process'
    path = require 'node:path'
    cli = path.resolve(__dirname, '../bin/kerf')
    mesh = path.resolve(__dirname, '../samples/calibration_cube.stl')
    run = (rest) -> spawn-sync process.exec-path, [cli, 'preview', mesh, '--perimeters'].concat(rest), { encoding: 'utf8' }
    for args in [['2.5'], ['2junk'], ['0'], ['-1'], ['9007199254740992'], []]
      result = run args
      assert.equal result.status, 1, args.join(' ')
      assert.ok result.stderr.includes('--perimeters must be a positive safe integer')
    for value in ['1', '2']
      result = run [value]
      assert.equal result.status, 0, result.stderr

describe "G-code output CLI", ->
  test-case "requires a path after either output flag and never consumes another option", ->
    { spawn-sync } = require 'node:child_process'
    fs = require 'node:fs'
    path = require 'node:path'
    os = require 'node:os'
    dir = fs.mkdtemp-sync(path.join(os.tmpdir!, 'kerf-out-'))
    cli = path.resolve(__dirname, '../bin/kerf')
    mesh = path.resolve(__dirname, '../samples/calibration_cube.stl')
    run = (rest) -> spawn-sync process.exec-path, [cli, 'slice', mesh].concat(rest), { cwd: dir, encoding: 'utf8' }
    try
      for flag in ['-o', '--out']
        for args in [[flag], [flag, '--svg', 'layer.svg']]
          result = run args
          assert.equal result.status, 1, args.join(' ')
          assert.ok result.stderr.includes(flag + ' requires an output path')
          assert.deep-equal fs.readdir-sync(dir), []
      accepted = run ['--out', 'cube.gcode', '--svg', 'layer.svg']
      assert.equal accepted.status, 0, accepted.stderr
      assert.ok fs.read-file-sync(path.join(dir, 'cube.gcode'), 'utf8').length > 0
      assert.ok fs.read-file-sync(path.join(dir, 'layer.svg'), 'utf8').starts-with('<svg')
    finally
      fs.rm-sync(dir, { recursive: true, force: true })

describe "Infill pattern CLI", ->
  test-case "rejects unknown or missing infill patterns instead of slicing rectilinear", ->
    { spawn-sync } = require 'node:child_process'
    fs = require 'node:fs'
    path = require 'node:path'
    os = require 'node:os'
    dir = fs.mkdtemp-sync(path.join(os.tmpdir!, 'kerf-pattern-'))
    cli = path.resolve(__dirname, '../bin/kerf')
    mesh = path.resolve(__dirname, '../samples/calibration_cube.stl')
    run = (command, rest) -> spawn-sync process.exec-path, [cli, command, mesh].concat(rest), { cwd: dir, encoding: 'utf8' }
    try
      for args in [['--pattern', 'bogus'], ['-p', 'gyriod'], ['--pattern', ''], ['--pattern'], ['--pattern', '--preview']]
        result = run 'slice', args.concat ['--out', 'cube.gcode']
        assert.equal result.status, 1, args.join(' ')
        assert.ok (result.stderr.includes('infill pattern') or result.stderr.includes('requires a pattern name')), result.stderr
        assert.deep-equal fs.readdir-sync(dir), []
      preview = run 'preview', ['--pattern', 'bogus']
      assert.equal preview.status, 1
      demo = spawn-sync process.exec-path, [cli, 'demo', '--pattern', 'bogus'], { cwd: dir, encoding: 'utf8' }
      assert.equal demo.status, 1
      assert.ok demo.stderr.includes("unknown infill pattern 'bogus'"), demo.stderr
      for name in ['rectilinear', 'gyroid', 'honeycomb', 'grid', 'concentric', 'hilbert', 'GRID']
        accepted = run 'slice', ['--pattern', name]
        assert.equal accepted.status, 0, accepted.stderr
        assert.ok accepted.stdout.includes("(" + name + ")"), accepted.stdout
    finally
      fs.rm-sync(dir, { recursive: true, force: true })
