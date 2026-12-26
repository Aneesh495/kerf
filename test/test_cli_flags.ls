{ describe, test-case, assert } = require './test_runner_utils'
{ spawnSync } = require 'node:child_process'
fs = require 'node:fs'
os = require 'node:os'
path = require 'node:path'

root = path.join __dirname, '..'
cli = path.join root, 'bin', 'kerf'
mesh = path.join root, 'samples', 'calibration_cube.stl'

run-cli = (args) -> spawnSync process.execPath, [cli, ...args], { encoding: 'utf8' }

describe 'CLI option validation', ->
  test-case 'rejects misspelled options without overwriting an existing output', ->
    temp = fs.mkdtempSync path.join(os.tmpdir!, 'kerf-flags-')
    out = path.join temp, 'prior.gcode'
    try
      fs.writeFileSync out, 'prior output'
      result = run-cli ['slice', mesh, '--out', out, '--layre-height', '0.5']
      assert.strictEqual result.status, 1
      assert.match result.stderr, /unknown option or argument: --layre-height/
      assert.strictEqual (fs.readFileSync out, 'utf8'), 'prior output'
    finally
      fs.rmSync temp, { recursive: true, force: true }

  test-case 'still accepts a mesh and options after its path', ->
    result = run-cli ['slice', mesh, '--layer-height', '0.5']
    assert.strictEqual result.status, 0, result.stderr
    assert.match result.stdout, /Layer Height:\s+0\.5 mm/


describe 'CLI output write failures', ->
  test-case 'reports an unwritable G-code path without a stack trace', ->
    result = run-cli ['slice', mesh, '--out', '/no/such/dir/out.gcode']
    assert.strictEqual result.status, 1
    assert.match result.stderr, /could not write G-code to \/no\/such\/dir\/out\.gcode: ENOENT/
    assert.doesNotMatch result.stderr, /\n\s+at /
    assert.doesNotMatch result.stdout, /Saved production G-code/

  test-case 'reports a directory used as the G-code path', ->
    result = run-cli ['slice', mesh, '--out', os.tmpdir!]
    assert.strictEqual result.status, 1
    assert.match result.stderr, /could not write G-code to .*: EISDIR/
    assert.doesNotMatch result.stderr, /\n\s+at /

  test-case 'reports an unwritable SVG path without a stack trace', ->
    result = run-cli ['slice', mesh, '--svg', '/no/such/dir/out.svg']
    assert.strictEqual result.status, 1
    assert.match result.stderr, /could not write SVG preview to \/no\/such\/dir\/out\.svg: ENOENT/
    assert.doesNotMatch result.stderr, /\n\s+at /
    assert.doesNotMatch result.stdout, /Exported layer/
