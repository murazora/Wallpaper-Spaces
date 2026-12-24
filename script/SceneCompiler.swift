import Foundation
import SpacesRenderer

guard CommandLine.arguments.dropFirst().first == "--shader-compile-helper" else { exit(2) }
exit(runSceneCompiler())
