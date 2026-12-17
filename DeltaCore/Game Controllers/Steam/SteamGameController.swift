//
//  SteamGameController.swift
//  DeltaCore
//
//  Native controller for the 2026 Steam Controller (Bluetooth).
//  Delta and DeltaCore are by Riley Testut and the Delta contributors.
//

import Foundation

/// A `GameController` fed by an app-level Steam Controller driver.
///
/// This is not a `GCController`. iOS does not expose the 2026 pad as a
/// gamepad, and `GCVirtualController` cannot carry a D-pad next to the left
/// stick or the Menu, View, and Steam buttons. The app decodes Bluetooth
/// reports and calls the setters below. Inputs use the MFi vocabulary and the
/// MFi default mapping, so each system's `Standard.deltamapping` still applies
/// and the controller shares saved MFi mappings.
///
/// Face buttons are positional (bottom/right/left/top are A/B/X/Y). The D-pad
/// stays separate from the left stick. Stick clicks are not part of
/// `MFiGameController.Input`, so they are not reported.
public final class SteamGameController: NSObject, GameController
{
    public let identifier: UUID
    
    public var name: String
    
    public var playerIndex: Int?
    
    public let inputType: GameControllerInputType = .mfi
    
    public private(set) lazy var defaultInputMapping: GameControllerInputMappingProtocol? = {
        guard let fileURL = Bundle.resources.url(forResource: "MFiGameController", withExtension: "deltamapping") else {
            fatalError("MFiGameController.deltamapping does not exist.")
        }
        
        do
        {
            let inputMapping = try GameControllerInputMapping(fileURL: fileURL)
            return inputMapping
        }
        catch
        {
            print(error)
            fatalError("MFiGameController.deltamapping does not exist.")
        }
    }()
    
    /// Directions currently held, including analog axes split into a direction.
    private var held = Set<MFiGameController.Input>()
    
    public init(identifier: UUID, name: String)
    {
        self.identifier = identifier
        self.name = name.isEmpty ? NSLocalizedString("Steam Controller", comment: "") : name
        
        super.init()
    }
    
    /// Press or release one digital input. Repeated calls with the same state do nothing.
    public func setDigital(_ input: MFiGameController.Input, pressed: Bool)
    {
        if pressed
        {
            guard !self.held.contains(input) else { return }
            
            self.held.insert(input)
            self.activate(input)
        }
        else
        {
            guard self.held.contains(input) else { return }
            
            self.held.remove(input)
            self.deactivate(input)
        }
    }
    
    /// Left stick, each axis from -1 to 1. Positive X is right and positive Y is up.
    public func setLeftStick(x: Float, y: Float)
    {
        self.setAxis(negative: .leftThumbstickLeft, positive: .leftThumbstickRight, value: x)
        self.setAxis(negative: .leftThumbstickDown, positive: .leftThumbstickUp, value: y)
    }
    
    /// Right stick, each axis from -1 to 1. Positive X is right and positive Y is up.
    public func setRightStick(x: Float, y: Float)
    {
        self.setAxis(negative: .rightThumbstickLeft, positive: .rightThumbstickRight, value: x)
        self.setAxis(negative: .rightThumbstickDown, positive: .rightThumbstickUp, value: y)
    }
    
    /// Releases every held input. Call this before unregistering the controller.
    public func releaseAll()
    {
        let inputs = self.held
        self.held.removeAll()
        
        for input in inputs
        {
            self.deactivate(input)
        }
    }
    
    private func setAxis(negative: MFiGameController.Input, positive: MFiGameController.Input, value: Float)
    {
        // Small motions inside this band are noise. Larger motions are passed
        // through so an analog stick keeps its travel. Digital systems apply
        // their own threshold on top of that value.
        let deadzone: Float = 0.15
        
        if value <= -deadzone
        {
            self.setDigital(positive, pressed: false)
            self.activate(negative, value: Double(-value))
            self.held.insert(negative)
        }
        else if value >= deadzone
        {
            self.setDigital(negative, pressed: false)
            self.activate(positive, value: Double(value))
            self.held.insert(positive)
        }
        else
        {
            self.setDigital(negative, pressed: false)
            self.setDigital(positive, pressed: false)
        }
    }
}
