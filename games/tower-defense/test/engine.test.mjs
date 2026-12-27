/**
 * Rules checks for how a run ends. No dependencies: `npm test`.
 */
import test from 'node:test';
import assert from 'node:assert/strict';
import { createGameState, updateGame } from '../src/game/engine.js';
import { createEnemy } from '../src/game/entities.js';
import { WAYPOINTS } from '../src/game/maps.js';
import { START_GOLD, WAVES, WAVE_BONUS_BASE, WAVE_BONUS_PER_WAVE } from '../src/game/constants.js';

const LAST_WAVE = WAVES.length - 1;

/** A fully spawned wave whose last enemy leaves the board on the next frame. */
function lastEnemyAtExit(waveIndex, lives) {
  const gs = createGameState(START_GOLD, lives);
  gs.waveIndex = waveIndex;
  gs.waveStarted = true;
  const enemy = createEnemy('grunt', waveIndex);
  const exit = WAYPOINTS[WAYPOINTS.length - 1];
  Object.assign(enemy, { x: exit.x, y: exit.y, waypointIndex: WAYPOINTS.length - 1 });
  gs.enemies.push(enemy);
  return gs;
}

/** Steps one frame and returns every UI patch merged, as App.jsx would see it. */
function step(gs) {
  const ui = {};
  updateGame(gs, 0.016, (patch) => Object.assign(ui, patch));
  return ui;
}

for (const waveIndex of [0, LAST_WAVE]) {
  test(`losing the last life to the last enemy of wave ${waveIndex + 1} is a loss with no bonus`, () => {
    const gs = lastEnemyAtExit(waveIndex, 1);
    const ui = step(gs);
    assert.equal(gs.lives, 0);
    assert.equal(gs.phase, 'gameover');
    assert.equal(gs.won, false);
    assert.equal(ui.won, false);
    assert.equal(gs.stats.goldEarned, 0);
    assert.equal(gs.gold, START_GOLD);
  });
}

test('leaking the last enemy of wave 20 with a life to spare still wins and pays the bonus', () => {
  const gs = lastEnemyAtExit(LAST_WAVE, 2);
  const ui = step(gs);
  assert.equal(gs.lives, 1);
  assert.equal(gs.phase, 'gameover');
  assert.equal(ui.won, true);
  assert.equal(gs.stats.goldEarned, WAVE_BONUS_BASE + LAST_WAVE * WAVE_BONUS_PER_WAVE);
});

test('leaking the last enemy of an earlier wave clears it and play continues', () => {
  const gs = lastEnemyAtExit(0, 2);
  const ui = step(gs);
  assert.equal(gs.phase, 'playing');
  assert.equal(ui.waveComplete, true);
  assert.equal(gs.stats.goldEarned, WAVE_BONUS_BASE);
});
