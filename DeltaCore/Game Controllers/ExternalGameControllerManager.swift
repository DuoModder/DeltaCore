//
//  ExternalGameControllerManager.swift
//  DeltaCore
//
//  Created by Riley Testut on 8/20/15.
//  Copyright © 2015 Riley Testut. All rights reserved.
//

import Foundation
import GameController

private let ExternalKeyboardStatusDidChange: @convention(c) (CFNotificationCenter?, UnsafeMutableRawPointer?, CFNotificationName?, UnsafeRawPointer?, CFDictionary?) -> Void = {
    (notificationCenter, observer, name, object, userInfo) in
    
    if ExternalGameControllerManager.shared.isKeyboardConnected
    {
        NotificationCenter.default.post(name: .externalKeyboardDidConnect, object: nil)
    }
    else
    {
        NotificationCenter.default.post(name: .externalKeyboardDidDisconnect, object: nil)
    }
}

public extension Notification.Name
{
    static let externalGameControllerDidConnect = Notification.Name("ExternalGameControllerDidConnectNotification")
    static let externalGameControllerDidDisconnect = Notification.Name("ExternalGameControllerDidDisconnectNotification")
    
    static let externalKeyboardDidConnect = Notification.Name("ExternalKeyboardDidConnect")
    static let externalKeyboardDidDisconnect = Notification.Name("ExternalKeyboardDidDisconnect")
}

@Observable
public class ExternalGameControllerManager: UIResponder
{
    public static let shared = ExternalGameControllerManager()
    
    //MARK: - Properties -
    /** Properties **/
    public private(set) var connectedControllers: [GameController] = []
    
    public var automaticallyAssignsPlayerIndexes: Bool
    
    /// While true, a hardware keyboard is not given a player slot.
    /// The 2026 Steam Controller reports itself as a keyboard until its driver turns that mode off.
    private var ignoresHardwareKeyboard = false
    
    internal var keyboardController: KeyboardGameController? {
        let keyboardController = self.connectedControllers.lazy.compactMap { $0 as? KeyboardGameController }.first
        return keyboardController
    }
    
    internal var prefersModernKeyboardHandling: Bool {
        if ProcessInfo.processInfo.isiOSAppOnMac
        {
            // Legacy keyboard handling doesn't work on macOS, so use modern handling instead.
            // It's still in development, but better than nothing.
            return true
        }
        else if #available(iOS 26.0, *)
        {
            // Legacy keyboard handling no longer works on iOS 26, RIP.
            return true
        }
        else
        {
            return false
        }
    }
    
    private var nextAvailablePlayerIndex: Int {
        var nextPlayerIndex = -1
        
        let sortedGameControllers = self.connectedControllers.sorted { ($0.playerIndex ?? -1) < ($1.playerIndex ?? -1) }
        for controller in sortedGameControllers
        {
            let playerIndex = controller.playerIndex ?? -1
            
            if abs(playerIndex - nextPlayerIndex) > 1
            {
                break
            }
            else
            {
                nextPlayerIndex = playerIndex
            }
        }
        
        nextPlayerIndex += 1
        
        return nextPlayerIndex
    }
    
    private override init()
    {
#if targetEnvironment(simulator)
        self.automaticallyAssignsPlayerIndexes = false
#else
        self.automaticallyAssignsPlayerIndexes = true
#endif
        
        super.init()
    }
}

//MARK: - Discovery -
/** Discovery **/
public extension ExternalGameControllerManager
{
    func startMonitoring()
    {
        for controller in GCController.controllers()
        {
            let externalController = MFiGameController(controller: controller)
            self.add(externalController)
        }
        
        self.addKeyboardControllerIfNeeded()
        
        NotificationCenter.default.addObserver(self, selector: #selector(ExternalGameControllerManager.mfiGameControllerDidConnect(_:)), name: .GCControllerDidConnect, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(ExternalGameControllerManager.mfiGameControllerDidDisconnect(_:)), name: .GCControllerDidDisconnect, object: nil)
        
        NotificationCenter.default.addObserver(self, selector: #selector(ExternalGameControllerManager.keyboardDidConnect(_:)), name: .externalKeyboardDidConnect, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(ExternalGameControllerManager.keyboardDidDisconnect(_:)), name: .externalKeyboardDidDisconnect, object: nil)
        
        if #available(iOS 14, *)
        {
            NotificationCenter.default.addObserver(self, selector: #selector(ExternalGameControllerManager.gcKeyboardDidConnect(_:)), name: .GCKeyboardDidConnect, object: nil)
            NotificationCenter.default.addObserver(self, selector: #selector(ExternalGameControllerManager.gcKeyboardDidDisconnect(_:)), name: .GCKeyboardDidDisconnect, object: nil)
        }
        else
        {
            let notificationCenter = CFNotificationCenterGetDarwinNotifyCenter()
            CFNotificationCenterAddObserver(notificationCenter, nil, ExternalKeyboardStatusDidChange, "GSEventHardwareKeyboardAttached" as CFString, nil, .deliverImmediately)
        }
    }
    
    func stopMonitoring()
    {
        NotificationCenter.default.removeObserver(self, name: .GCControllerDidConnect, object: nil)
        NotificationCenter.default.removeObserver(self, name: .GCControllerDidDisconnect, object: nil)
        
        NotificationCenter.default.removeObserver(self, name: .externalKeyboardDidConnect, object: nil)
        NotificationCenter.default.removeObserver(self, name: .externalKeyboardDidDisconnect, object: nil)
        
        self.connectedControllers.removeAll()
    }
    
    func startWirelessControllerDiscovery(withCompletionHandler completionHandler: (() -> Void)?)
    {
        GCController.startWirelessControllerDiscovery(completionHandler: completionHandler)
    }
    
    func stopWirelessControllerDiscovery()
    {
        GCController.stopWirelessControllerDiscovery()
    }
}

//MARK: - External Keyboard -
public extension ExternalGameControllerManager
{
    // Implementation based on Ian McDowell's tweet: https://twitter.com/ian_mcdowell/status/844572113759547392
    var isKeyboardConnected: Bool {
        if #available(iOS 14, *)
        {
            return GCKeyboard.coalesced != nil
        }
        else
        {
            guard let uiKeyboardClass: AnyObject = NSClassFromString("UIKeyboard") else { return false }
            
            let selector = NSSelectorFromString("shouldMinimizeForHardwareKeyboard")
            guard uiKeyboardClass.responds(to: selector) else { return false }
            
            if let _ = uiKeyboardClass.perform(selector)
            {
                // Returns non-nil value when true, so return true ourselves.
                return true
            }
            
            return false
        }
    }
    
    override func keyPressesBegan(_ presses: Set<KeyPress>, with event: UIEvent)
    {
        for case let keyboardController as KeyboardGameController in self.connectedControllers
        {
            keyboardController.keyPressesBegan(presses, with: event)
        }
    }
    
    override func keyPressesEnded(_ presses: Set<KeyPress>, with event: UIEvent)
    {
        for case let keyboardController as KeyboardGameController in self.connectedControllers
        {
            keyboardController.keyPressesEnded(presses, with: event)
        }
    }
}

//MARK: - Managing Controllers -
public extension ExternalGameControllerManager
{
    /// Adds a controller that did not come from `GCController` or the keyboard, and gives it a player index.
    func register(_ controller: GameController)
    {
        guard !self.connectedControllers.contains(where: { $0.isEqual(controller) }) else { return }
        
        self.add(controller)
    }
    
    /// Removes a controller previously passed to `register(_:)`.
    func unregister(_ controller: GameController)
    {
        self.remove(controller)
    }
    
    /// Drops the keyboard controller while a Steam Controller session is suppressing lizard-mode keys.
    func setIgnoresHardwareKeyboard(_ ignores: Bool)
    {
        guard ignores != self.ignoresHardwareKeyboard else { return }
        
        self.ignoresHardwareKeyboard = ignores
        
        if ignores
        {
            guard let keyboardController = self.keyboardController else { return }
            guard let index = self.connectedControllers.firstIndex(where: { $0.isEqual(keyboardController) }) else { return }
            
            // Drop the keyboard before announcing it, and close the player-index gap
            // so a Steam pad registered next takes the first player index.
            self.connectedControllers.remove(at: index)
            self.compactPlayerIndexes()
            NotificationCenter.default.post(name: .externalGameControllerDidDisconnect, object: keyboardController)
        }
        else
        {
            self.addKeyboardControllerIfNeeded()
        }
    }
}

private extension ExternalGameControllerManager
{
    func add(_ controller: GameController)
    {
        if self.automaticallyAssignsPlayerIndexes
        {
            let playerIndex = self.nextAvailablePlayerIndex
            controller.playerIndex = playerIndex
        }
        
        self.connectedControllers.append(controller)
        
        NotificationCenter.default.post(name: .externalGameControllerDidConnect, object: controller)
    }
    
    func remove(_ controller: GameController)
    {
        guard let index = self.connectedControllers.firstIndex(where: { $0.isEqual(controller) }) else { return }
        
        self.connectedControllers.remove(at: index)
        
        NotificationCenter.default.post(name: .externalGameControllerDidDisconnect, object: controller)
    }
    
    /// Rewrites player indexes to 0, 1, 2… in their current order.
    func compactPlayerIndexes()
    {
        guard self.automaticallyAssignsPlayerIndexes else { return }
        
        let sorted = self.connectedControllers.sorted { ($0.playerIndex ?? Int.max) < ($1.playerIndex ?? Int.max) }
        for (index, controller) in sorted.enumerated()
        {
            controller.playerIndex = index
        }
    }
}

//MARK: - MFi Game Controllers -
private extension ExternalGameControllerManager
{
    @objc func mfiGameControllerDidConnect(_ notification: Notification)
    {
        guard let controller = notification.object as? GCController else { return }
        
        let externalController = MFiGameController(controller: controller)
        self.add(externalController)
    }
    
    @objc func mfiGameControllerDidDisconnect(_ notification: Notification)
    {
        guard let controller = notification.object as? GCController else { return }
        
        for externalController in self.connectedControllers
        {
            guard let mfiController = externalController as? MFiGameController else { continue }
            
            if mfiController.controller == controller
            {
                self.remove(externalController)
            }
        }
    }
    
    @available(iOS 14.0, *)
    @objc func gcKeyboardDidConnect(_ notification: Notification)
    {
        NotificationCenter.default.post(name: .externalKeyboardDidConnect, object: nil)
    }
    
    @available(iOS 14.0, *)
    @objc func gcKeyboardDidDisconnect(_ notification: Notification)
    {
        NotificationCenter.default.post(name: .externalKeyboardDidDisconnect, object: nil)
    }
}

//MARK: - Keyboard Game Controllers -
private extension ExternalGameControllerManager
{
    @objc func keyboardDidConnect(_ notification: Notification)
    {
        self.addKeyboardControllerIfNeeded()
    }
    
    func addKeyboardControllerIfNeeded()
    {
        guard self.keyboardController == nil else { return }
        guard !self.ignoresHardwareKeyboard else { return }
        guard self.isKeyboardConnected else { return }
        guard !self.coalescedKeyboardLooksLikeSteamController else { return }
        
        let keyboard = self.prefersModernKeyboardHandling ? GCKeyboard.coalesced : nil
        let keyboardController = KeyboardGameController(keyboard: keyboard)
        self.add(keyboardController)
    }
    
    var coalescedKeyboardLooksLikeSteamController: Bool {
        guard #available(iOS 14, *) else { return false }
        
        let name = GCKeyboard.coalesced?.vendorName?.lowercased() ?? ""
        return name.contains("steam") || name.contains("valve")
    }
    
    @objc func keyboardDidDisconnect(_ notification: Notification)
    {
        guard let keyboardController = self.keyboardController else { return }
        
        self.remove(keyboardController)
    }
}
