//
//  math_setting_section_view.swift
//  Fluster
//
//  Created by Andrew on 4/30/26.
//

import FlusterData
import FlusterSwift
import SwiftUI

struct MathSettingSectionView: View {
  // Same key and default as FlusterSwift's ShowEquationLabelsToggle.
  @AppStorage(AppStorageKeys.showEquationLabels.rawValue) private var strategy:
    EquationNumberingStrategy = .all

  var body: some View {
    Section {
      Picker(selection: $strategy) {
        ForEach(EquationNumberingStrategy.allCases, id: \.self) { strat in
          Text(strat.toString()).tag(strat)
        }
      } label: {
        Text("Equation labels")
        Text("Which block equations show a number beside them.")
      }
      .pickerStyle(.radioGroup)
    } header: {
      Text("Math")
    }
  }
}

#Preview {
  Form { MathSettingSectionView() }.formStyle(.grouped)
}
