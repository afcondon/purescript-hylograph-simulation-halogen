-- | The two emitters deliver what the simulation says, in order, to a
-- | Halogen subscriber.
-- |
-- | Both run under Node: the framework-agnostic emitter is driven by hand,
-- | and the engine's simulation by `tick`, which needs no animation frame.
module Test.Main where

import Prelude

import Data.Array as Array
import Effect (Effect)
import Effect.Console (log)
import Effect.Ref as Ref
import Halogen.Subscription as HS
import Hylograph.ForceEngine.Events (defaultCallbacks)
import Hylograph.ForceEngine.Halogen (SimulationEvent(..), subscribeToSimulation, toHalogenEmitter)
import Hylograph.ForceEngine.Simulation (create, createWithCallbacks, defaultConfig, tick)
import Hylograph.ForceEngine.Simulation as ForceSimulation
import Hylograph.Simulation.Emitter as Emitter
import Test.Assert (assertEqual)

main :: Effect Unit
main = do
  log "=== hylograph-simulation-halogen ==="
  toHalogenEmitterForwardsInOrder
  toHalogenEmitterStopsAtUnsubscribe
  callbackSimulationEmitsItsEvents
  plainSimulationEmitsNothing

-- | Everything the simulation emits reaches the Halogen subscriber, in order.
toHalogenEmitterForwardsInOrder :: Effect Unit
toHalogenEmitterForwardsInOrder = do
  { emitter, handle } <- Emitter.create
  halogenEmitter <- toHalogenEmitter emitter
  received <- Ref.new []
  _ <- HS.subscribe halogenEmitter \event -> Ref.modify_ (_ `Array.snoc` event) received
  let
    sent =
      [ Emitter.Started
      , Emitter.Tick { alpha: 0.5, nodeCount: 3 }
      , Emitter.Stopped
      , Emitter.Completed
      ]
  Array.foldM (\_ event -> Emitter.emit handle event) unit sent
  actual <- Ref.read received
  assertEqual { actual, expected: sent }
  log "  ✓ toHalogenEmitter forwards every event, in order"

-- | Once the Halogen subscription is cancelled, as a component's are when
-- | it is finalized, nothing more reaches it.
toHalogenEmitterStopsAtUnsubscribe :: Effect Unit
toHalogenEmitterStopsAtUnsubscribe = do
  { emitter, handle } <- Emitter.create
  halogenEmitter <- toHalogenEmitter emitter
  received <- Ref.new []
  subscription <- HS.subscribe halogenEmitter \event -> Ref.modify_ (_ `Array.snoc` event) received
  Emitter.emit handle Emitter.Started
  HS.unsubscribe subscription
  Emitter.emit handle Emitter.Stopped
  actual <- Ref.read received
  assertEqual { actual, expected: [ Emitter.Started ] }
  log "  ✓ toHalogenEmitter delivers nothing after unsubscribe"

-- | A simulation made with callbacks: each tick emits one `Tick`, and each
-- | call of its start, alpha-threshold and stop callbacks emits one
-- | `Started`, `AlphaDecayed` and `Stopped`.
-- |
-- | The threshold callback is called by hand, not reached by ticking: when
-- | it fires is the engine's decision (hylograph-simulation 2.0.1 fires it
-- | on two consecutive ticks per threshold), and this package's job is only
-- | to turn each call into one event.
callbackSimulationEmitsItsEvents :: Effect Unit
callbackSimulationEmitsItsEvents = do
  callbacks <- defaultCallbacks
  simulation :: ForceSimulation.Simulation () () <- createWithCallbacks defaultConfig callbacks
  halogenEmitter <- subscribeToSimulation simulation
  received <- Ref.new []
  _ <- HS.subscribe halogenEmitter \event -> Ref.modify_ (_ `Array.snoc` event) received

  join (Ref.read callbacks.onStart)
  Array.foldM (\_ _ -> void (tick simulation)) unit (Array.range 1 40)
  onAlphaThreshold <- Ref.read callbacks.onAlphaThreshold
  onAlphaThreshold 0.25
  join (Ref.read callbacks.onStop)

  events <- Ref.read received
  let
    isTick = case _ of
      Tick -> true
      _ -> false
  assertEqual { actual: Array.length (Array.filter isTick events), expected: 40 }
  assertEqual
    { actual: Array.filter (not isTick) events
    , expected: [ Started, AlphaDecayed 0.25, Stopped ]
    }
  assertEqual { actual: Array.head events, expected: pure Started }
  assertEqual { actual: Array.last events, expected: pure Stopped }
  log "  ✓ subscribeToSimulation emits a Tick per tick, and one event per callback call"

-- | A simulation made with plain `create` has no callbacks to take over,
-- | so the emitter never fires.
plainSimulationEmitsNothing :: Effect Unit
plainSimulationEmitsNothing = do
  simulation :: ForceSimulation.Simulation () () <- create defaultConfig
  halogenEmitter <- subscribeToSimulation simulation
  received <- Ref.new 0
  _ <- HS.subscribe halogenEmitter \_ -> Ref.modify_ (_ + 1) received
  Array.foldM (\_ _ -> void (tick simulation)) unit (Array.range 1 40)
  actual <- Ref.read received
  assertEqual { actual, expected: 0 }
  log "  ✓ a simulation made without callbacks emits nothing"
