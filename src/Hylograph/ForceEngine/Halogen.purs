-- | Halogen Integration for Force Simulations
-- |
-- | Provides subscription-based API for integrating simulations with Halogen components.
-- |
-- | ## Recommended: High-Level API with Unified Events
-- |
-- | ```purescript
-- | import Hylograph.Simulation (runSimulation, SimulationEvent(..))
-- | import Hylograph.ForceEngine.Halogen (toHalogenEmitter)
-- |
-- | handleAction Initialize = do
-- |   { handle, events } <- liftEffect $ runSimulation config
-- |   halogenEmitter <- liftEffect $ toHalogenEmitter events
-- |   void $ H.subscribe $ halogenEmitter <#> SimEvent
-- |
-- | handleAction (SimEvent event) = case event of
-- |   Tick { alpha } -> H.modify_ _ { alpha = alpha }
-- |   Completed -> liftEffect $ log "Done!"
-- |   _ -> pure unit
-- | ```
-- |
-- | ## Lower level: a simulation made with callbacks
-- |
-- | For a `Hylograph.ForceEngine.Simulation` made with `createWithCallbacks`:
-- |
-- | ```purescript
-- | handleAction Initialize = do
-- |   callbacks <- liftEffect defaultCallbacks
-- |   sim <- liftEffect $ createWithCallbacks config callbacks
-- |   emitter <- liftEffect $ subscribeToSimulation sim
-- |   void $ H.subscribe $ emitter <#> SimulationEvent
-- | ```
module Hylograph.ForceEngine.Halogen
  ( -- * High-Level API (recommended)
    toHalogenEmitter
  , module SimEmitterExport

    -- * A simulation made with callbacks
  , subscribeToSimulation
  , module EngineExport
  ) where

import Prelude

import Effect (Effect)
import Effect.Ref as Ref
import Halogen.Subscription as HS
import Data.Maybe (Maybe(..))

-- High-level unified emitter (from Hylograph.Simulation)
import Hylograph.Simulation.Emitter as Emitter
import Hylograph.Simulation.Emitter (SimulationEmitter)
import Hylograph.Simulation.Emitter (SimulationEmitter) as SimEmitterExport
import Hylograph.Simulation (SimulationEvent) as HighLevel

-- The engine's own events, for a simulation made with callbacks
import Hylograph.ForceEngine.Events (SimulationEvent(..), SimulationCallbacks)
import Hylograph.ForceEngine.Events (SimulationEvent(..), SimulationCallbacks) as EngineExport
import Hylograph.ForceEngine.Simulation (Simulation, getCallbacks)

-- =============================================================================
-- High-Level API (Recommended)
-- =============================================================================

-- | Convert a framework-agnostic SimulationEmitter to Halogen's Emitter.
-- |
-- | This is the recommended way to integrate simulations with Halogen.
-- | It works with either engine, using the same event model.
-- |
-- | ```purescript
-- | import Hylograph.Simulation (runSimulation, SimulationEvent(..))
-- | import Hylograph.ForceEngine.Halogen (toHalogenEmitter)
-- |
-- | handleAction Initialize = do
-- |   { handle, events } <- liftEffect $ runSimulation config
-- |   halogenEmitter <- liftEffect $ toHalogenEmitter events
-- |   void $ H.subscribe $ halogenEmitter <#> SimEvent
-- |
-- | handleAction (SimEvent event) = case event of
-- |   Tick { alpha, nodeCount } -> do
-- |     H.modify_ _ { alpha = alpha }
-- |   Completed -> do
-- |     liftEffect $ log "Simulation converged!"
-- |   Started -> pure unit
-- |   Stopped -> pure unit
-- | ```
-- |
-- | Each Halogen subscription is its own subscription to the simulation's
-- | emitter, and cancelling it (as Halogen does when the component is
-- | finalized) unsubscribes from the simulation too.
toHalogenEmitter :: SimulationEmitter -> Effect (HS.Emitter HighLevel.SimulationEvent)
toHalogenEmitter simEmitter = pure (HS.makeEmitter (Emitter.subscribe simEmitter))

-- =============================================================================
-- A simulation made with callbacks
-- =============================================================================

-- | A Halogen emitter of the engine's events (`Tick`, `Started`, `Stopped`,
-- | `AlphaDecayed`) for a `Hylograph.ForceEngine.Simulation`.
-- |
-- | The simulation must have been made with `createWithCallbacks`; made
-- | with plain `create`, it has no callbacks and the emitter never fires.
-- |
-- | It takes the callbacks over: whatever was written to them before
-- | (`onSimulationTick updateDOM callbacks`, say) is replaced, and so is an
-- | earlier `subscribeToSimulation` of the same simulation. Do per-tick DOM
-- | work in the Halogen handler for `Tick`, or keep it in the callbacks and
-- | do not use this.
subscribeToSimulation
  :: forall row linkRow
   . Simulation row linkRow
  -> Effect (HS.Emitter SimulationEvent)
subscribeToSimulation sim = do
  { emitter, listener } <- HS.create
  case getCallbacks sim of
    Nothing -> pure unit
    Just callbacks -> wireUpCallbacks listener callbacks
  pure emitter

wireUpCallbacks :: HS.Listener SimulationEvent -> SimulationCallbacks -> Effect Unit
wireUpCallbacks listener callbacks = do
  Ref.write (HS.notify listener Tick) callbacks.onTick
  Ref.write (HS.notify listener Started) callbacks.onStart
  Ref.write (HS.notify listener Stopped) callbacks.onStop
  Ref.write (\alpha -> HS.notify listener (AlphaDecayed alpha)) callbacks.onAlphaThreshold
