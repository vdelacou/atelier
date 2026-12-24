package com.example.app.api;

import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.RestController;

@RestController
public class OrdersController {
  @Autowired private JdbcClient database;

  @GetMapping("/api/orders/{id}")
  public String one(@PathVariable String id) {
    return database.sql("SELECT status FROM orders WHERE id = :id").param("id", id).query(String.class).single();
  }
}
